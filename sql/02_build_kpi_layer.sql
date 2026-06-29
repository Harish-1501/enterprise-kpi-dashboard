/*
  02_build_kpi_layer.sql
  ─────────────────────────────────────────────────────────────────────────────
  Builds the kpi schema tables from staging — the "single source of truth"
  that Power BI connects to. Run after 01_create_schema.sql.

  This layer is rebuilt nightly (TRUNCATE + INSERT) rather than using UPDATEs,
  because incremental logic on the ServiceNow export was causing drift:
  ticket updates in ServiceNow would silently overwrite already-correct rows.
  Nightly full rebuild costs ~4 minutes on our dataset — acceptable.
*/

USE [ITSM_Analytics];
GO

-- ── kpi.dim_date ─────────────────────────────────────────────────────────────
-- Date dimension for time-intelligence in Power BI
IF OBJECT_ID('kpi.dim_date', 'U') IS NOT NULL DROP TABLE kpi.dim_date;
GO

CREATE TABLE kpi.dim_date (
    date_key            INT         NOT NULL PRIMARY KEY,  -- YYYYMMDD
    full_date           DATE        NOT NULL,
    year                INT         NOT NULL,
    quarter             INT         NOT NULL,
    month               INT         NOT NULL,
    month_name          NVARCHAR(10) NOT NULL,
    month_year          CHAR(7)     NOT NULL,
    week_of_year        INT         NOT NULL,
    day_of_week         INT         NOT NULL,
    day_name            NVARCHAR(10) NOT NULL,
    is_weekday          BIT         NOT NULL,
    is_month_start      BIT         NOT NULL,
    is_month_end        BIT         NOT NULL,
    fiscal_quarter      INT         NOT NULL  -- assumes April fiscal year start
);
GO

-- Populate date dimension: 2024-01-01 to 2026-12-31
WITH DateSeries AS (
    SELECT CAST('2024-01-01' AS DATE) AS d
    UNION ALL
    SELECT DATEADD(DAY, 1, d)
    FROM DateSeries
    WHERE d < '2026-12-31'
)
INSERT INTO kpi.dim_date
SELECT
    CONVERT(INT, FORMAT(d, 'yyyyMMdd'))                                     AS date_key,
    d                                                                       AS full_date,
    YEAR(d)                                                                 AS year,
    DATEPART(QUARTER, d)                                                    AS quarter,
    MONTH(d)                                                                AS month,
    DATENAME(MONTH, d)                                                      AS month_name,
    FORMAT(d, 'yyyy-MM')                                                    AS month_year,
    DATEPART(WEEK, d)                                                       AS week_of_year,
    DATEPART(WEEKDAY, d)                                                    AS day_of_week,
    DATENAME(WEEKDAY, d)                                                    AS day_name,
    CASE WHEN DATEPART(WEEKDAY, d) IN (1, 7) THEN 0 ELSE 1 END            AS is_weekday,
    CASE WHEN DAY(d) = 1 THEN 1 ELSE 0 END                                AS is_month_start,
    CASE WHEN d = EOMONTH(d) THEN 1 ELSE 0 END                            AS is_month_end,
    -- Fiscal quarter: April = Q1, July = Q2, Oct = Q3, Jan = Q4
    CASE
        WHEN MONTH(d) IN (4,5,6)   THEN 1
        WHEN MONTH(d) IN (7,8,9)   THEN 2
        WHEN MONTH(d) IN (10,11,12) THEN 3
        ELSE 4
    END                                                                     AS fiscal_quarter
FROM DateSeries
OPTION (MAXRECURSION 1500);
GO

-- ── kpi.fact_incidents ────────────────────────────────────────────────────────
-- Enriched incident fact table (main table for all KPI calculations)
IF OBJECT_ID('kpi.fact_incidents', 'U') IS NOT NULL DROP TABLE kpi.fact_incidents;
GO

CREATE TABLE kpi.fact_incidents (
    incident_key            BIGINT          NOT NULL IDENTITY(1,1) PRIMARY KEY,
    ticket_id               VARCHAR(20)     NOT NULL,
    created_date            DATETIME2(0)    NOT NULL,
    created_date_key        INT             NOT NULL,   -- FK to kpi.dim_date
    resolved_date           DATETIME2(0)    NULL,
    resolved_date_key       INT             NULL,
    priority                CHAR(2)         NOT NULL,
    priority_sort           INT             NOT NULL,   -- 1=P1 ... 4=P4
    category                NVARCHAR(50)    NOT NULL,
    subcategory             NVARCHAR(100)   NULL,
    team_id                 INT             NOT NULL,
    team_name               NVARCHAR(50)    NOT NULL,
    agent_id                INT             NOT NULL,
    status                  NVARCHAR(20)    NOT NULL,
    is_open                 BIT             NOT NULL,
    sla_response_met        BIT             NULL,
    sla_resolution_met      BIT             NULL,
    response_time_minutes   DECIMAL(10,1)   NULL,
    resolution_time_hours   DECIMAL(10,2)   NULL,
    sla_response_threshold  INT             NOT NULL,   -- from sla_rules join
    sla_resolution_threshold INT            NOT NULL,
    csat_score              DECIMAL(3,1)    NULL,
    is_repeat_incident      BIT             NOT NULL,
    business_unit           NVARCHAR(50)    NULL,
    month_year              CHAR(7)         NOT NULL,
    day_of_week             INT             NOT NULL,
    hour_of_day             INT             NOT NULL
);
GO

INSERT INTO kpi.fact_incidents
SELECT
    i.ticket_id,
    i.created_date,
    CONVERT(INT, FORMAT(CAST(i.created_date AS DATE), 'yyyyMMdd'))             AS created_date_key,
    i.resolved_date,
    CASE WHEN i.resolved_date IS NOT NULL
         THEN CONVERT(INT, FORMAT(CAST(i.resolved_date AS DATE), 'yyyyMMdd'))
         ELSE NULL END                                                          AS resolved_date_key,
    i.priority,
    CASE i.priority WHEN 'P1' THEN 1 WHEN 'P2' THEN 2 WHEN 'P3' THEN 3 ELSE 4 END AS priority_sort,
    i.category,
    i.subcategory,
    i.team_id,
    t.team_name,
    i.agent_id,
    i.status,
    CASE WHEN i.resolved_date IS NULL THEN 1 ELSE 0 END                        AS is_open,
    i.sla_response_met,
    i.sla_resolution_met,
    i.response_time_minutes,
    i.resolution_time_hours,
    s.response_minutes                                                          AS sla_response_threshold,
    s.resolution_hours                                                          AS sla_resolution_threshold,
    i.csat_score,
    i.is_repeat_incident,
    i.business_unit,
    i.month_year,
    DATEPART(WEEKDAY, i.created_date)                                           AS day_of_week,
    DATEPART(HOUR, i.created_date)                                              AS hour_of_day
FROM staging.incidents i
JOIN staging.teams    t ON i.team_id   = t.team_id
JOIN staging.sla_rules s ON i.priority = s.priority;
GO

-- ── kpi.fact_service_requests ─────────────────────────────────────────────────
IF OBJECT_ID('kpi.fact_service_requests', 'U') IS NOT NULL DROP TABLE kpi.fact_service_requests;
GO

INSERT INTO kpi.fact_service_requests
SELECT
    r.request_id,
    r.created_date,
    CONVERT(INT, FORMAT(CAST(r.created_date AS DATE), 'yyyyMMdd'))             AS created_date_key,
    r.resolved_date,
    r.request_type,
    r.business_unit,
    r.team_id,
    t.team_name,
    r.fulfillment_time_days,
    r.sla_met,
    r.month_year
FROM staging.service_requests r
JOIN staging.teams t ON r.team_id = t.team_id;
GO

PRINT 'KPI layer built successfully.';
GO
