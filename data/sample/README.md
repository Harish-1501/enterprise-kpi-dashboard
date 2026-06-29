# Sample Data

Run `python src/generate_itsm_data.py` to generate all CSVs here.

## Files Generated

| File | Rows | Description |
|------|------|-------------|
| `incidents.csv` | ~40,000 | IT incident tickets with timestamps, priority, SLA status |
| `service_requests.csv` | ~10,000 | Service request tickets |
| `agents.csv` | ~120 | Support agents with team assignment |
| `teams.csv` | 8 | Team metadata and capacity |
| `sla_rules.csv` | 4 | SLA thresholds by priority |

## Schema — incidents.csv

| Column | Type | Description |
|--------|------|-------------|
| ticket_id | string | INC-XXXXXX unique ID |
| created_date | datetime | When ticket was opened |
| resolved_date | datetime | When ticket was closed (null if open) |
| priority | string | P1/P2/P3/P4 |
| category | string | Infrastructure / App / Network / Security / DB / Cloud / EUC |
| subcategory | string | Specific issue type |
| team_id | int | Assigned team |
| agent_id | int | Assigned agent |
| status | string | Open / In Progress / Resolved / Closed |
| sla_response_met | bool | Was first response within SLA? |
| sla_resolution_met | bool | Was resolution within SLA? |
| response_time_minutes | float | Actual response time |
| resolution_time_hours | float | Actual resolution time |
| csat_score | float | Customer satisfaction 1–5 (null if not rated) |
| is_repeat_incident | bool | Same issue recurred within 30 days |
| business_unit | string | Which BU raised the ticket |
| month_year | string | YYYY-MM for easy grouping |
