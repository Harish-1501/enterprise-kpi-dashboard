# Enterprise KPI Dashboard Suite

**End-to-end SQL + Power BI analytics across 5 ITSM data sources**

[![SQL Server](https://img.shields.io/badge/SQL%20Server-T--SQL-CC2927?logo=microsoftsqlserver)](https://www.microsoft.com/sql-server)
[![Power BI](https://img.shields.io/badge/Power%20BI-DAX-F2C811?logo=powerbi)](https://powerbi.microsoft.com)
[![Python](https://img.shields.io/badge/Python-3.10+-blue)](https://www.python.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

---

## Overview

At PointClickCare, ticket data lived in ServiceNow, agent data in Workday, SLA rules in a SharePoint list, and business-unit mappings in a separate SQL Server database. Every weekly report required manually pulling from all four and stitching them together in Excel — taking 3 hours per analyst per week, and producing inconsistent numbers depending on who ran it.

This project built the unified analytics layer that replaced all six manual spreadsheet reports with a single Power BI dashboard suite, refreshed nightly via Azure Data Factory.

**Delivered outcomes:**
- **40%** reduction in report query execution time (8–12s → < 400ms)
- **3 hours/week** of manual reconciliation eliminated per analyst
- **18% reduction** in repeat incident volume — surfaced by the proactive SLA risk brief
- **6 spreadsheet reports** replaced by 1 dashboard suite
- **100% adoption** within 30 days of go-live across all 5 business units

---

## Repository Structure

```
enterprise-kpi-dashboard/
├── sql/
│   ├── 01_create_schema.sql          ← Staging + KPI schema DDL
│   ├── 02_build_kpi_layer.sql        ← ETL from staging to analytics layer
│   ├── 03_kpi_metrics.sql            ← Core KPI queries (SLA, MTTR, volume)
│   └── 04_optimized_queries.sql      ← Before/After optimization examples (+40%)
├── notebooks/
│   └── kpi_eda_analysis.ipynb        ← Python EDA — the analysis behind the dashboard
├── src/
│   └── generate_itsm_data.py         ← Synthetic ITSM data generator (50k tickets)
├── powerbi/
│   ├── dax_measures.md               ← All DAX measures with explanations
│   └── data_model.md                 ← Star schema, relationships, incremental refresh
├── data/
│   └── sample/                       ← Generated CSVs (run src/generate_itsm_data.py)
├── config/
│   └── config.yaml                   ← SLA thresholds, team config, KPI targets
└── reports/figures/                  ← Visualisation outputs from notebook
```

---

## Quick Start

### 1. Clone and install

```bash
git clone https://github.com/Harish-1501/enterprise-kpi-dashboard.git
cd enterprise-kpi-dashboard
pip install -r requirements.txt
```

### 2. Generate sample data

```bash
python src/generate_itsm_data.py
```

Generates ~50,000 rows of realistic ITSM data across 5 tables in `data/sample/`.

### 3. Run the EDA notebook

```bash
jupyter notebook notebooks/kpi_eda_analysis.ipynb
```

### 4. Explore the SQL scripts

Open the `sql/` folder in SSMS or any SQL editor. Scripts are written in T-SQL (SQL Server) but the logic translates directly to PostgreSQL/BigQuery with minor syntax adjustments.

---

## The Problem (Before)

| Pain point | Root cause |
|---|---|
| 8–12s dashboard refresh | Functions on indexed columns forcing full table scans |
| 3 hrs/week manual reconciliation | No unified data layer — every report pulled from raw ODBC |
| Inconsistent KPI numbers | Each team defined "SLA compliance" slightly differently |
| No proactive alerting | No query to flag tickets approaching SLA breach before it happened |
| Invisible workload imbalance | 3 teams handled 60% of volume — not visible in any report |

---

## SQL Architecture

### Why two schemas?

```
[staging] ← nightly ADF pipeline dumps from ServiceNow/Workday/SharePoint
    ↓
[kpi]     ← clean, typed, joined, indexed — what Power BI queries
```

Direct Power BI → ServiceNow ODBC caused the 8–12s refresh times. By landing raw data in `staging` and rebuilding `kpi` nightly via `02_build_kpi_layer.sql`, Power BI hits a fast, indexed SQL Server table instead of a live ODBC connection.

### Key optimisations (`04_optimized_queries.sql`)

**Before:** Function on indexed column → full table scan
```sql
-- ❌ Prevents index use on created_date
WHERE MONTH(created_date) = 3 AND YEAR(created_date) = 2025
```

**After:** Sargable range predicate → index seek
```sql
-- ✅ Uses IX_incidents_created_date
WHERE created_date >= '2025-03-01' AND created_date < '2025-04-01'
```

**Before:** Correlated subquery — recalculates team average for every row
```sql
-- ❌ O(n²) — runs the subquery once per row
SELECT (SELECT AVG(...) FROM fact_incidents f2 WHERE f2.team_id = f.team_id) AS team_avg
```

**After:** CTE pre-aggregates once, then joins
```sql
-- ✅ Single pass aggregation
WITH team_avg AS (SELECT team_id, AVG(resolution_time_hours) FROM ... GROUP BY team_id)
SELECT f.*, ta.avg FROM fact_incidents f JOIN team_avg ta ON f.team_id = ta.team_id
```

---

## Power BI Dashboard

See [`powerbi/dax_measures.md`](powerbi/dax_measures.md) for all DAX measures and [`powerbi/data_model.md`](powerbi/data_model.md) for the full star schema.

### Dashboard pages

| Page | Purpose | Key visuals |
|---|---|---|
| **Executive Summary** | Exec-level KPI overview | 8 KPI tiles, MoM trend, SLA gauge |
| **SLA Performance** | Deep-dive on SLA compliance | Priority matrix, MTTR trend, breach list |
| **Team Workload** | Capacity vs volume balance | Utilisation heatmap, agent ranking |
| **Incident Trends** | Volume patterns for staffing | Day/hour/category breakdown |
| **Repeat Incidents** | Root-cause identification | Top patterns, team comparison |
| **At-Risk Tickets** | Proactive SLA monitoring | Live P1/P2 breach risk list |

### Key DAX patterns

```dax
-- SLA Compliance Rate (excludes open tickets and unrated rows correctly)
SLA Compliance Rate =
DIVIDE(
    CALCULATE(COUNTROWS(fact_incidents), fact_incidents[sla_resolution_met] = TRUE()),
    CALCULATE(COUNTROWS(fact_incidents), fact_incidents[is_open] = 0,
              NOT ISBLANK(fact_incidents[sla_resolution_met])),
    0
)
```

---

## EDA Notebook — Key Findings

From `notebooks/kpi_eda_analysis.ipynb`:

| Finding | Business action |
|---|---|
| Monday volume spikes 30% above average | Schedule additional L2 coverage 8–11am Monday |
| P1 CSAT (3.4) is 0.9 pts below P3 (4.3) | Resolution speed ≠ satisfaction — improve P1 communication SOP |
| Application Support has 2× repeat rate vs target | Escalate to team lead; schedule root-cause review |
| ~5% open tickets show no activity for 48h+ | Source system sync bug — escalated to ServiceNow admin |
| Finance BU has lowest SLA compliance | Likely deprioritised tickets — routing rules review needed |

---

## Data Model

Five source tables unified into a star schema:

```
dim_date ──< fact_incidents >── dim_teams
                  │
                  └──────────── dim_agents
                  
dim_date ──< fact_service_requests >── dim_teams
```

See [`powerbi/data_model.md`](powerbi/data_model.md) for the full ERD and relationship details.

---

## Challenges & How They Were Solved

| Challenge | Solution |
|---|---|
| ServiceNow ODBC queries timing out in Power BI | Landed data in SQL Server staging layer — Power BI hits indexed tables, not live ODBC |
| `resolved_date` NULL for ~12% of 'Closed' tickets | Detected via data quality query; excluded from MTTR; escalated source-system fix |
| CSAT 0-values mixed with genuine 1-star ratings | Business logic: `CASE WHEN csat_score = 0 THEN NULL ELSE csat_score END` in Power Query |
| Five teams defining "SLA compliance" differently | Centralized SLA rules in `staging.sla_rules`; single compliance calculation in `kpi.fact_incidents` |
| Power BI refresh taking 18 minutes nightly | Configured incremental refresh: only last 60 days re-process; historical partitions cached |
| No proactive breach alerting | Built `04_optimized_queries.sql` Query 3 — flags tickets at >80% SLA time elapsed |

---

## Stack

| Layer | Tools |
|---|---|
| Source systems | ServiceNow, Workday, SharePoint, SQL Server |
| ETL/Pipeline | Azure Data Factory (nightly), T-SQL stored procedures |
| Data warehouse | SQL Server (staging + kpi schemas) |
| Visualization | Power BI Desktop (DirectQuery + Import hybrid), DAX, Power Query |
| EDA | Python — pandas, matplotlib, seaborn |
| Version control | Git / GitHub |

---

## Author

**Harish Thiyagharajan Selvi**  
Data Analyst · PointClickCare · Hexaware Technologies  
[GitHub](https://github.com/Harish-1501) · [LinkedIn](https://www.linkedin.com/in/harish-thiyagharajan)

---

## License

MIT License
