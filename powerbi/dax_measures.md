# DAX Measures Library

All measures used in the Enterprise KPI Dashboard Power BI file.
Organised by dashboard page. These are reference implementations — paste into Power BI Desktop's Modeling view.

---

## Core KPI Measures

### SLA Compliance Rate
```dax
SLA Compliance Rate =
VAR resolved_tickets =
    CALCULATE(
        COUNTROWS( fact_incidents ),
        fact_incidents[is_open] = 0,
        NOT ISBLANK( fact_incidents[sla_resolution_met] )
    )
VAR sla_met =
    CALCULATE(
        COUNTROWS( fact_incidents ),
        fact_incidents[is_open] = 0,
        fact_incidents[sla_resolution_met] = TRUE()
    )
RETURN
    DIVIDE( sla_met, resolved_tickets, 0 )
```
*Format: Percentage, 1 decimal. Target line: 95%.*

---

### SLA Compliance Rate (Response)
```dax
SLA Response Rate =
DIVIDE(
    CALCULATE( COUNTROWS(fact_incidents), fact_incidents[sla_response_met] = TRUE() ),
    CALCULATE( COUNTROWS(fact_incidents), NOT ISBLANK(fact_incidents[sla_response_met]) ),
    0
)
```

---

### Mean Time to Resolution (MTTR)
```dax
Avg Resolution Hours =
CALCULATE(
    AVERAGE( fact_incidents[resolution_time_hours] ),
    fact_incidents[is_open] = 0,
    NOT ISBLANK( fact_incidents[resolution_time_hours] )
)
```
*Format: Decimal number, 1 decimal place. Lower = better.*

---

### Average CSAT Score
```dax
Avg CSAT =
CALCULATE(
    AVERAGE( fact_incidents[csat_score] ),
    NOT ISBLANK( fact_incidents[csat_score] )
)
```
*Format: Decimal, 2 decimals. Target: ≥ 4.2.*

---

### Open Ticket Backlog
```dax
Open Tickets =
CALCULATE(
    COUNTROWS( fact_incidents ),
    fact_incidents[is_open] = TRUE()
)
```

---

### Repeat Incident Rate
```dax
Repeat Incident Rate =
DIVIDE(
    CALCULATE( COUNTROWS(fact_incidents), fact_incidents[is_repeat_incident] = TRUE() ),
    COUNTROWS( fact_incidents ),
    0
)
```
*Format: Percentage. Target: < 12%.*

---

## Month-over-Month Comparison Measures

### SLA MoM Change
```dax
SLA MoM Change =
VAR current_month  = [SLA Compliance Rate]
VAR previous_month =
    CALCULATE(
        [SLA Compliance Rate],
        DATEADD( dim_date[full_date], -1, MONTH )
    )
RETURN
    current_month - previous_month
```
*Format: Percentage, 1 decimal. Use conditional formatting: green if > 0, red if < 0.*

---

### Ticket Volume MoM %
```dax
Volume MoM % =
VAR current_vol  = COUNTROWS( fact_incidents )
VAR previous_vol =
    CALCULATE(
        COUNTROWS( fact_incidents ),
        DATEADD( dim_date[full_date], -1, MONTH )
    )
RETURN
    DIVIDE( current_vol - previous_vol, previous_vol, BLANK() )
```

---

## Time Intelligence Measures

### Running Total — Tickets YTD
```dax
Tickets YTD =
CALCULATE(
    COUNTROWS( fact_incidents ),
    DATESYTD( dim_date[full_date] )
)
```

---

### Rolling 4-Week Average (SLA)
```dax
SLA 4-Week Rolling Avg =
CALCULATE(
    [SLA Compliance Rate],
    DATESINPERIOD( dim_date[full_date], LASTDATE(dim_date[full_date]), -28, DAY )
)
```
*Use this as the trend line on the main SLA chart — smooths weekly noise.*

---

## Team Workload Measures

### Team Utilisation %
```dax
Team Utilisation % =
VAR open_tickets = [Open Tickets]
VAR capacity     = SELECTEDVALUE( teams[capacity] ) * 5  -- 5 = target tickets/agent/week
RETURN
    DIVIDE( open_tickets, capacity, 0 )
```
*Format: Percentage. Conditional formatting: > 100% = red, 80–100% = amber, < 80% = green.*

---

### P1/P2 % of Volume
```dax
Critical Incident % =
DIVIDE(
    CALCULATE(
        COUNTROWS( fact_incidents ),
        fact_incidents[priority] IN { "P1", "P2" }
    ),
    COUNTROWS( fact_incidents ),
    0
)
```

---

## Conditional Formatting Helpers

### SLA Traffic Light
```dax
SLA Traffic Light =
SWITCH(
    TRUE(),
    [SLA Compliance Rate] >= 0.95, "Green",
    [SLA Compliance Rate] >= 0.90, "Amber",
    "Red"
)
```
*Bind to background color: Green=#10B981, Amber=#F59E0B, Red=#EF4444.*

---

## Power Query Notes

Key transformations applied in Power Query before DAX:

1. **Type casting**: `TotalCharges` and `resolution_time_hours` promoted to `Decimal Number` — avoids implicit conversion in DAX `AVERAGE()`.
2. **Null handling**: `csat_score` nulls replaced with `null` (not 0) so `AVERAGE()` excludes unrated tickets correctly.
3. **Date table relationship**: `dim_date[date_key]` linked to `fact_incidents[created_date_key]` as Many-to-One, single direction.
4. **Incremental refresh**: Configured on `fact_incidents` with `RangeStart`/`RangeEnd` parameters — only the last 60 days refresh nightly; historical data cached.
