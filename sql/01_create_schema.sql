/*
  01_create_schema.sql
  ─────────────────────────────────────────────────────────────────────────────
  Creates the unified ITSM analytics schema in SQL Server (T-SQL).

  Context: At PointClickCare, ticket data lived in ServiceNow, agent data in
  Workday, SLA rules in a SharePoint list, and business unit mappings in a
  separate SQL Server database. This schema unifies all 5 sources into a
  single analytics layer that Power BI can query without joins across servers.

  Design choices:
  - Source tables land in [staging] schema (raw, no transforms)
  - Analytics tables land in [kpi] schema (clean, typed, enriched)
  - All datetime columns stored as DATETIME2(0) — avoids the implicit
    conversion penalty we saw in the original ServiceNow ODBC connector
    which was storing timestamps as NVARCHAR and causing a ~40% slowdown
    on range queries.
*/

USE [ITSM_Analytics];
GO

-- ── Schemas ──────────────────────────────────────────────────────────────────
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'staging')
    EXEC('CREATE SCHEMA staging');
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'kpi')
    EXEC('CREATE SCHEMA kpi');
GO

-- ── staging.incidents ─────────────────────────────────────────────────────────
-- Raw landing table from ServiceNow export (refreshed nightly via ADF pipeline)
IF OBJECT_ID('staging.incidents', 'U') IS NOT NULL DROP TABLE staging.incidents;
GO

CREATE TABLE staging.incidents (
    ticket_id               VARCHAR(20)     NOT NULL,
    created_date            DATETIME2(0)    NOT NULL,
    resolved_date           DATETIME2(0)    NULL,
    priority                CHAR(2)         NOT NULL,   -- P1/P2/P3/P4
    category                NVARCHAR(50)    NOT NULL,
    subcategory             NVARCHAR(100)   NULL,
    team_id                 INT             NOT NULL,
    agent_id                INT             NOT NULL,
    status                  NVARCHAR(20)    NOT NULL,
    sla_response_met        BIT             NULL,
    sla_resolution_met      BIT             NULL,
    response_time_minutes   DECIMAL(10,1)   NULL,
    resolution_time_hours   DECIMAL(10,2)   NULL,
    csat_score              DECIMAL(3,1)    NULL,
    is_repeat_incident      BIT             NOT NULL    DEFAULT 0,
    business_unit           NVARCHAR(50)    NULL,
    month_year              CHAR(7)         NOT NULL,   -- YYYY-MM
    _loaded_at              DATETIME2(0)    NOT NULL    DEFAULT SYSDATETIME()
);
GO

-- ── staging.service_requests ──────────────────────────────────────────────────
IF OBJECT_ID('staging.service_requests', 'U') IS NOT NULL DROP TABLE staging.service_requests;
GO

CREATE TABLE staging.service_requests (
    request_id              VARCHAR(20)     NOT NULL,
    created_date            DATETIME2(0)    NOT NULL,
    resolved_date           DATETIME2(0)    NULL,
    request_type            NVARCHAR(100)   NOT NULL,
    business_unit           NVARCHAR(50)    NULL,
    team_id                 INT             NOT NULL,
    fulfillment_time_days   DECIMAL(8,2)    NULL,
    sla_met                 BIT             NULL,
    month_year              CHAR(7)         NOT NULL,
    _loaded_at              DATETIME2(0)    NOT NULL    DEFAULT SYSDATETIME()
);
GO

-- ── staging.agents ────────────────────────────────────────────────────────────
IF OBJECT_ID('staging.agents', 'U') IS NOT NULL DROP TABLE staging.agents;
GO

CREATE TABLE staging.agents (
    agent_id                INT             NOT NULL    PRIMARY KEY,
    team_id                 INT             NOT NULL,
    team_name               NVARCHAR(50)    NOT NULL,
    experience_years        DECIMAL(4,1)    NOT NULL,
    avg_csat                DECIMAL(3,2)    NULL,
    _loaded_at              DATETIME2(0)    NOT NULL    DEFAULT SYSDATETIME()
);
GO

-- ── staging.teams ─────────────────────────────────────────────────────────────
IF OBJECT_ID('staging.teams', 'U') IS NOT NULL DROP TABLE staging.teams;
GO

CREATE TABLE staging.teams (
    team_id                 INT             NOT NULL    PRIMARY KEY,
    team_name               NVARCHAR(50)    NOT NULL,
    capacity                INT             NOT NULL,
    _loaded_at              DATETIME2(0)    NOT NULL    DEFAULT SYSDATETIME()
);
GO

-- ── staging.sla_rules ─────────────────────────────────────────────────────────
IF OBJECT_ID('staging.sla_rules', 'U') IS NOT NULL DROP TABLE staging.sla_rules;
GO

CREATE TABLE staging.sla_rules (
    priority                CHAR(2)         NOT NULL    PRIMARY KEY,
    response_minutes        INT             NOT NULL,
    resolution_hours        INT             NOT NULL,
    _loaded_at              DATETIME2(0)    NOT NULL    DEFAULT SYSDATETIME()
);
GO

PRINT 'Schema and staging tables created successfully.';
GO
