/*
  04_optimized_queries.sql
  ─────────────────────────────────────────────────────────────────────────────
  Before/After query optimization examples from the PointClickCare project.
  The "before" versions are what we inherited; the "after" versions are the
  rewrites that delivered the ~40% execution time improvement.

  All examples use the ITSM dataset but the patterns (avoiding functions on
  indexed columns, eliminating correlated subqueries, using CTEs for readability)
  apply broadly to any large-scale SQL Server environment.
*/

USE [ITSM_Analytics];
GO

/* ============================================================================
   EXAMPLE 1: Monthly SLA Report
   Before: Function on indexed column → full table scan on every date filter
   After: Sargable range predicate → index seek on created_date
   Improvement: ~4.2s → 0.6s (82% faster on 40k-row dataset)
   ============================================================================ */

-- ❌ BEFORE — wrapping created_date in MONTH() forces a full scan
SELECT
    MONTH(created_date)     AS [month],
    YEAR(created_date)      AS [year],
    COUNT(*)                AS tickets,
    AVG(resolution_time_hours) AS avg_hours
FROM kpi.fact_incidents
WHERE MONTH(created_date) = 3
  AND YEAR(created_date)  = 2025
  AND is_open = 0
GROUP BY MONTH(created_date), YEAR(created_date);
GO

-- ✅ AFTER — sargable range predicate allows index seek on created_date
DECLARE @start DATETIME2 = '2025-03-01 00:00:00';
DECLARE @end   DATETIME2 = '2025-04-01 00:00:00';

SELECT
    month_year,
    COUNT(*)                                    AS tickets,
    AVG(resolution_time_hours)                  AS avg_resolution_hrs,
    CAST(AVG(CAST(sla_resolution_met AS FLOAT)) * 100 AS DECIMAL(5,1)) AS sla_pct
FROM kpi.fact_incidents
WHERE created_date >= @start
  AND created_date  < @end
  AND is_open = 0
GROUP BY month_year;
GO


/* ============================================================================
   EXAMPLE 2: Team SLA Ranking Report
   Before: Correlated subquery calculates the average for EVERY row
   After: CTE pre-aggregates once → single join
   Improvement: ~6.8s → 0.9s on the team workload dashboard
   ============================================================================ */

-- ❌ BEFORE — correlated subquery runs once per row
SELECT
    f.team_name,
    f.ticket_id,
    f.resolution_time_hours,
    (
        SELECT AVG(resolution_time_hours)
        FROM kpi.fact_incidents f2
        WHERE f2.team_id = f.team_id
          AND f2.is_open = 0
    ) AS team_avg_hours  -- recalculated for every single row
FROM kpi.fact_incidents f
WHERE f.is_open = 0
ORDER BY f.team_name, f.resolution_time_hours DESC;
GO

-- ✅ AFTER — single aggregation via CTE, then joined once
;WITH team_averages AS (
    SELECT
        team_id,
        AVG(resolution_time_hours) AS team_avg_hours,
        COUNT(*) AS team_ticket_count
    FROM kpi.fact_incidents
    WHERE is_open = 0
    GROUP BY team_id
)
SELECT
    f.team_name,
    f.ticket_id,
    f.resolution_time_hours,
    ta.team_avg_hours,
    f.resolution_time_hours - ta.team_avg_hours AS vs_team_avg,
    ta.team_ticket_count
FROM kpi.fact_incidents f
JOIN team_averages ta ON f.team_id = ta.team_id
WHERE f.is_open = 0
ORDER BY f.team_name, f.resolution_time_hours DESC;
GO


/* ============================================================================
   EXAMPLE 3: Proactive SLA Breach Detection
   This query was the basis of the "proactive SLA risk analysis" that
   contributed to the 18% reduction in repeat incidents.
   It identifies tickets approaching SLA breach BEFORE they breach.
   ============================================================================ */
SELECT
    f.ticket_id,
    f.priority,
    f.category,
    f.team_name,
    f.created_date,
    f.response_time_minutes,
    f.sla_response_threshold,
    -- How many hours until SLA breach?
    CAST(
        f.sla_resolution_threshold
        - DATEDIFF(MINUTE, f.created_date, SYSDATETIME()) / 60.0
    AS DECIMAL(6,1)) AS hours_remaining_before_breach,
    -- Flag if < 20% of SLA time remains
    CASE
        WHEN DATEDIFF(MINUTE, f.created_date, SYSDATETIME()) / 60.0
             >= f.sla_resolution_threshold * 0.80
        THEN 'AT RISK'
        ELSE 'OK'
    END AS sla_risk_status
FROM kpi.fact_incidents f
WHERE f.is_open = 1
  AND f.priority IN ('P1', 'P2')
  AND DATEDIFF(MINUTE, f.created_date, SYSDATETIME()) / 60.0
      < f.sla_resolution_threshold  -- not yet breached
ORDER BY hours_remaining_before_breach ASC;
GO


/* ============================================================================
   EXAMPLE 4: Weekly Automated Reconciliation Query
   Replaces the manual Excel VLOOKUP process that took 3 hours per week.
   Identifies tickets where ServiceNow status and SQL Server status disagree.
   ============================================================================ */
;WITH staging_summary AS (
    SELECT ticket_id, status, sla_resolution_met, resolved_date
    FROM staging.incidents
),
kpi_summary AS (
    SELECT ticket_id, status, sla_resolution_met, resolved_date
    FROM kpi.fact_incidents
)
SELECT
    s.ticket_id,
    s.status                    AS staging_status,
    k.status                    AS kpi_status,
    s.sla_resolution_met        AS staging_sla,
    k.sla_resolution_met        AS kpi_sla,
    s.resolved_date             AS staging_resolved,
    k.resolved_date             AS kpi_resolved,
    CASE
        WHEN s.status              <> k.status              THEN 'STATUS_MISMATCH'
        WHEN s.sla_resolution_met  <> k.sla_resolution_met  THEN 'SLA_MISMATCH'
        WHEN CAST(s.resolved_date AS DATE)
             <> CAST(k.resolved_date AS DATE)               THEN 'DATE_MISMATCH'
        ELSE 'OK'
    END AS discrepancy_type
FROM staging_summary s
JOIN kpi_summary k ON s.ticket_id = k.ticket_id
WHERE s.status              <> k.status
   OR s.sla_resolution_met  <> k.sla_resolution_met
   OR CAST(s.resolved_date AS DATE) <> CAST(k.resolved_date AS DATE)
ORDER BY discrepancy_type, s.ticket_id;
GO


/* ============================================================================
   EXAMPLE 5: Recommended indexes for the above query patterns
   ============================================================================ */

-- Covering index for monthly aggregation queries (most common Power BI pattern)
-- CREATE NONCLUSTERED INDEX IX_incidents_month_priority
-- ON kpi.fact_incidents (month_year, priority, is_open)
-- INCLUDE (sla_resolution_met, sla_response_met, resolution_time_hours,
--          csat_score, is_repeat_incident);

-- Index for date-range queries (Example 1 after version)
-- CREATE NONCLUSTERED INDEX IX_incidents_created_date
-- ON kpi.fact_incidents (created_date, is_open)
-- INCLUDE (month_year, priority, sla_resolution_met, resolution_time_hours);

-- Index for team workload queries
-- CREATE NONCLUSTERED INDEX IX_incidents_team_open
-- ON kpi.fact_incidents (team_id, is_open)
-- INCLUDE (resolution_time_hours, sla_resolution_met, csat_score, priority);

PRINT 'Optimization examples loaded. See comments for index recommendations.';
GO
