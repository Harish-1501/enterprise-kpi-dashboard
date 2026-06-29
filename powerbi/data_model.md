# Power BI Data Model

## Star Schema Design

```
                    ┌─────────────────┐
                    │   dim_date      │
                    │─────────────────│
                    │ date_key (PK)   │
                    │ full_date       │
                    │ year, quarter   │
                    │ month, week     │
                    │ is_weekday      │
                    │ fiscal_quarter  │
                    └────────┬────────┘
                             │ 1:Many
              ┌──────────────┼──────────────┐
              │              │              │
    ┌─────────┴───────┐      │   ┌──────────┴──────────┐
    │ fact_incidents  │      │   │ fact_service_requests│
    │─────────────────│      │   │─────────────────────-│
    │ incident_key PK │      │   │ request_id PK        │
    │ ticket_id       │      │   │ created_date_key FK  │
    │ created_date_key├──────┘   │ request_type         │
    │ priority        │          │ business_unit        │
    │ category        │          │ team_id FK           │
    │ team_id FK      │          │ fulfillment_days     │
    │ agent_id FK     │          │ sla_met              │
    │ sla_response_met│          └──────────────────────┘
    │ sla_resol_met   │
    │ resolution_hrs  │
    │ csat_score      │
    │ is_repeat       │
    └────────┬────────┘
             │ Many:1 (team_id)
    ┌────────┴────────┐
    │   dim_teams     │
    │─────────────────│
    │ team_id (PK)    │
    │ team_name       │
    │ capacity        │
    └─────────────────┘
```

## Relationship Summary

| From | To | Type | Direction |
|------|-----|------|-----------|
| fact_incidents[created_date_key] | dim_date[date_key] | Many:1 | Single |
| fact_incidents[team_id] | dim_teams[team_id] | Many:1 | Single |
| fact_incidents[agent_id] | dim_agents[agent_id] | Many:1 | Single |
| fact_service_requests[created_date_key] | dim_date[date_key] | Many:1 | Single |
| fact_service_requests[team_id] | dim_teams[team_id] | Many:1 | Single |

> **No bidirectional filters.** Bidirectional cross-filtering was disabled on all relationships after we saw unexpected aggregation results in the team workload view — a classic Power BI gotcha where a filter on fact_incidents was leaking through to fact_service_requests via the shared dim_teams dimension.

## Dashboard Pages

| Page | Primary table | Key visuals |
|------|--------------|-------------|
| **Executive Summary** | fact_incidents | KPI tiles, MoM trend, SLA gauge |
| **SLA Performance** | fact_incidents | Priority matrix, MTTR trend, breach list |
| **Team Workload** | fact_incidents + dim_teams | Utilisation heat map, agent league table |
| **Incident Trends** | fact_incidents + dim_date | Volume by day/week/month, category breakdown |
| **Service Requests** | fact_service_requests | Fulfillment trend, type breakdown, SLA |
| **Repeat Incidents** | fact_incidents | Top patterns, team comparison, root-cause drill |

## Incremental Refresh Config

```
RangeStart: datetime(2024, 1, 1, 0, 0, 0)
RangeEnd:   datetime(2026, 12, 31, 23, 59, 59)

Store rows from: 2 years before refresh date
Only refresh: last 60 days
```

This reduced the nightly refresh from 18 minutes → 4 minutes by caching historical partitions.
