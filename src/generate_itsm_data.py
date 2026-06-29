"""
Generates realistic synthetic ITSM (IT Service Management) data
mimicking a ServiceNow-style environment across 5 source tables.

Calibrated to reflect real enterprise IT operations:
  - 50,000 tickets over 2 years (~480/week)
  - ~8 teams, ~120 agents
  - P1 incidents rare (~2%), P3/P4 dominate (~65%)
  - SLA compliance ~91% overall (P1 higher, P4 lower)
  - Repeat incidents ~14% (driven by infrastructure and network)
  - CSAT skewed high but P1 pulls it down

This mirrors the data Harish worked with at PointClickCare (ServiceNow → SQL Server).
"""

import os
import sys
import numpy as np
import pandas as pd
from datetime import datetime, timedelta

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

RANDOM_STATE = 42
rng = np.random.default_rng(RANDOM_STATE)


# ── Reference data ──────────────────────────────────────────────────────────

TEAMS = [
    {"team_id": 1, "team_name": "Infrastructure",       "capacity": 20},
    {"team_id": 2, "team_name": "Application Support",  "capacity": 25},
    {"team_id": 3, "team_name": "Service Desk",         "capacity": 30},
    {"team_id": 4, "team_name": "Network Operations",   "capacity": 15},
    {"team_id": 5, "team_name": "Security",             "capacity": 10},
    {"team_id": 6, "team_name": "Database",             "capacity": 12},
    {"team_id": 7, "team_name": "Cloud Ops",            "capacity": 8},
    {"team_id": 8, "team_name": "End User Computing",   "capacity": 18},
]

CATEGORIES = {
    "Infrastructure":      {"team_id": 1, "weight": 0.18},
    "Application Support": {"team_id": 2, "weight": 0.22},
    "Service Desk":        {"team_id": 3, "weight": 0.20},
    "Network":             {"team_id": 4, "weight": 0.12},
    "Security":            {"team_id": 5, "weight": 0.08},
    "Database":            {"team_id": 6, "weight": 0.09},
    "Cloud":               {"team_id": 7, "weight": 0.05},
    "End User Computing":  {"team_id": 8, "weight": 0.06},
}

SUBCATEGORIES = {
    "Infrastructure":      ["Server Down", "Storage Full", "Backup Failure", "Hardware Fault", "OS Patch"],
    "Application Support": ["App Crash", "Login Issue", "Performance Degradation", "Feature Request", "Integration Error"],
    "Service Desk":        ["Password Reset", "Access Request", "Software Install", "VPN Issue", "Printer"],
    "Network":             ["Connectivity Loss", "Latency Spike", "DNS Failure", "Firewall Rule", "VPN Tunnel"],
    "Security":            ["Malware Alert", "Phishing Attempt", "Access Violation", "Certificate Expired", "Vulnerability"],
    "Database":            ["Query Timeout", "Replication Lag", "Space Alert", "Corruption", "Deadlock"],
    "Cloud":               ["Resource Quota", "Cost Spike", "Deployment Failure", "IAM Error", "Auto-Scale"],
    "End User Computing":  ["Laptop Issue", "Monitor", "Software Update", "MFA Setup", "Data Transfer"],
}

BUSINESS_UNITS = ["Operations", "Finance", "Sales", "HR", "Engineering",
                  "Customer Success", "Legal", "Marketing"]

SLA_RULES = {
    "P1": {"response_min": 15,  "resolution_hrs": 4,  "weight": 0.02},
    "P2": {"response_min": 60,  "resolution_hrs": 8,  "weight": 0.10},
    "P3": {"response_min": 240, "resolution_hrs": 24, "weight": 0.48},
    "P4": {"response_min": 480, "resolution_hrs": 72, "weight": 0.40},
}

# SLA compliance probability by priority (realistic enterprise numbers)
SLA_COMPLIANCE = {
    "P1": {"response": 0.96, "resolution": 0.88},
    "P2": {"response": 0.94, "resolution": 0.91},
    "P3": {"response": 0.93, "resolution": 0.94},
    "P4": {"response": 0.91, "resolution": 0.89},
}


def generate_agents(n_agents: int = 120) -> pd.DataFrame:
    """Generate support agent roster across teams."""
    agents = []
    agent_id = 1
    for team in TEAMS:
        n = max(1, int(n_agents * team["capacity"] / 138))
        for _ in range(n):
            agents.append({
                "agent_id": agent_id,
                "team_id": team["team_id"],
                "team_name": team["team_name"],
                "experience_years": round(rng.uniform(0.5, 12), 1),
                "avg_csat": round(rng.normal(4.1, 0.4), 2),
            })
            agent_id += 1
    return pd.DataFrame(agents)


def generate_incidents(n_tickets: int = 40000, start_date: str = "2024-01-01") -> pd.DataFrame:
    """
    Generate incident tickets with realistic distributions.

    Key design decisions:
    - Ticket volume follows weekly seasonality (Mon-Fri peak, weekend trough)
    - P1/P2 incidents spike after major deployments (simulated as monthly events)
    - Resolution times log-normally distributed (most fast, some very slow)
    - Repeat incidents cluster in Infrastructure and Network teams
    - CSAT only filled for ~65% of tickets (realistic response rate)
    """
    start = datetime.strptime(start_date, "%Y-%m-%d")
    end = start + timedelta(days=730)  # 2 years

    categories = list(CATEGORIES.keys())
    cat_weights = [CATEGORIES[c]["weight"] for c in categories]
    priorities = list(SLA_RULES.keys())
    priority_weights = [SLA_RULES[p]["weight"] for p in priorities]

    agents_df = generate_agents()
    agent_ids = agents_df["agent_id"].values
    agent_teams = dict(zip(agents_df["agent_id"], agents_df["team_id"]))

    records = []
    ticket_num = 100001

    # Generate daily ticket counts with weekly seasonality
    all_dates = pd.date_range(start, end, freq="D")
    day_weights = np.array([1.3, 1.2, 1.1, 1.1, 1.0, 0.3, 0.2])  # Mon–Sun
    daily_counts = np.array([
        max(1, int(rng.poisson(n_tickets / len(all_dates)) *
                   day_weights[d.dayofweek]))
        for d in all_dates
    ])
    # Scale to hit target total
    scale = n_tickets / daily_counts.sum()
    daily_counts = np.maximum(1, (daily_counts * scale).astype(int))

    for day_date, day_count in zip(all_dates, daily_counts):
        for _ in range(day_count):
            # Category → team → agent
            cat = rng.choice(categories, p=cat_weights)
            team_id = CATEGORIES[cat]["team_id"]
            team_agents = [a for a, t in agent_teams.items() if t == team_id]
            agent_id = int(rng.choice(team_agents)) if team_agents else int(rng.choice(agent_ids))

            priority = rng.choice(priorities, p=priority_weights)
            sla = SLA_RULES[priority]
            sla_comp = SLA_COMPLIANCE[priority]

            # Created timestamp — business hours weighted
            hour = int(rng.choice(range(8, 19), p=[0.03, 0.05, 0.12, 0.14, 0.12,
                                                     0.10, 0.09, 0.09, 0.09, 0.08,
                                                     0.06, 0.03]))
            minute = int(rng.integers(0, 60))
            created = day_date.replace(hour=hour, minute=minute)

            # Response time
            resp_met = rng.random() < sla_comp["response"]
            if resp_met:
                resp_min = rng.uniform(1, sla["response_min"] * 0.9)
            else:
                resp_min = rng.uniform(sla["response_min"] * 1.05,
                                        sla["response_min"] * 4)

            # Resolution time (log-normal for realistic long tail)
            res_met = rng.random() < sla_comp["resolution"]
            if res_met:
                res_hrs = float(np.clip(
                    rng.lognormal(np.log(sla["resolution_hrs"] * 0.5), 0.5),
                    0.1, sla["resolution_hrs"] * 0.99
                ))
            else:
                res_hrs = float(rng.uniform(
                    sla["resolution_hrs"] * 1.1,
                    sla["resolution_hrs"] * 5
                ))

            # ~5% of tickets still open (recent + P3/P4 low priority backlog)
            is_open = (rng.random() < 0.05) and (priority in ["P3", "P4"]) and \
                      ((end - day_date).days < 30)

            resolved_date = None if is_open else created + timedelta(hours=res_hrs)
            status = "Open" if is_open else (
                "Resolved" if rng.random() > 0.15 else "Closed"
            )

            # Repeat incident — higher for Infra and Network
            repeat_base = 0.20 if cat in ["Infrastructure", "Network"] else 0.10
            is_repeat = rng.random() < repeat_base

            # CSAT — only ~65% response rate, skewed high but P1/P2 pull down
            csat = None
            if not is_open and rng.random() < 0.65:
                if priority == "P1":
                    csat = round(float(np.clip(rng.normal(3.4, 0.8), 1, 5)), 1)
                elif priority == "P2":
                    csat = round(float(np.clip(rng.normal(3.9, 0.7), 1, 5)), 1)
                else:
                    csat = round(float(np.clip(rng.normal(4.3, 0.6), 1, 5)), 1)

            subcats = SUBCATEGORIES.get(cat, ["General"])
            subcat = rng.choice(subcats)
            bu = rng.choice(BUSINESS_UNITS)

            records.append({
                "ticket_id": f"INC-{ticket_num}",
                "created_date": created.strftime("%Y-%m-%d %H:%M:%S"),
                "resolved_date": resolved_date.strftime("%Y-%m-%d %H:%M:%S") if resolved_date else None,
                "priority": priority,
                "category": cat,
                "subcategory": subcat,
                "team_id": int(team_id),
                "agent_id": int(agent_id),
                "status": status,
                "sla_response_met": bool(resp_met),
                "sla_resolution_met": bool(res_met) if not is_open else None,
                "response_time_minutes": round(float(resp_min), 1),
                "resolution_time_hours": round(res_hrs, 2) if not is_open else None,
                "csat_score": csat,
                "is_repeat_incident": bool(is_repeat),
                "business_unit": bu,
                "month_year": created.strftime("%Y-%m"),
            })
            ticket_num += 1

    df = pd.DataFrame(records)
    print(f"Generated {len(df):,} incidents | Open: {(df['status']=='Open').sum():,} | "
          f"SLA Resolution met: {df['sla_resolution_met'].mean():.1%}")
    return df


def generate_service_requests(n: int = 10000, start_date: str = "2024-01-01") -> pd.DataFrame:
    """Generate service request tickets (separate from incidents)."""
    start = datetime.strptime(start_date, "%Y-%m-%d")
    req_types = [
        "New User Setup", "Software License", "Access Grant", "Hardware Request",
        "Data Export", "Report Request", "VPN Access", "Email Distribution List",
        "SharePoint Site", "Contractor Onboarding",
    ]
    records = []
    for i in range(n):
        days_offset = int(rng.integers(0, 730))
        created = start + timedelta(days=days_offset,
                                    hours=int(rng.integers(8, 18)),
                                    minutes=int(rng.integers(0, 60)))
        tat_days = float(np.clip(rng.lognormal(1.5, 0.7), 0.5, 30))
        resolved = created + timedelta(days=tat_days)
        bu = rng.choice(BUSINESS_UNITS)
        req_type = rng.choice(req_types)
        records.append({
            "request_id": f"REQ-{200001 + i}",
            "created_date": created.strftime("%Y-%m-%d %H:%M:%S"),
            "resolved_date": resolved.strftime("%Y-%m-%d %H:%M:%S"),
            "request_type": req_type,
            "business_unit": bu,
            "team_id": int(rng.integers(1, 9)),
            "fulfillment_time_days": round(tat_days, 2),
            "sla_met": bool(tat_days <= 5),
            "month_year": created.strftime("%Y-%m"),
        })
    return pd.DataFrame(records)


def generate_all(output_dir: str = "data/sample"):
    os.makedirs(output_dir, exist_ok=True)

    print("Generating agents...")
    agents = generate_agents()
    agents.to_csv(f"{output_dir}/agents.csv", index=False)
    print(f"  {len(agents)} agents saved")

    print("Generating teams...")
    teams_df = pd.DataFrame(TEAMS)
    teams_df.to_csv(f"{output_dir}/teams.csv", index=False)

    print("Generating SLA rules...")
    sla_df = pd.DataFrame([
        {"priority": p, "response_minutes": v["response_min"],
         "resolution_hours": v["resolution_hrs"]}
        for p, v in SLA_RULES.items()
    ])
    sla_df.to_csv(f"{output_dir}/sla_rules.csv", index=False)

    print("Generating incidents (this takes ~30 seconds)...")
    incidents = generate_incidents(n_tickets=40000)
    incidents.to_csv(f"{output_dir}/incidents.csv", index=False)
    print(f"  {len(incidents):,} incidents saved")

    print("Generating service requests...")
    requests = generate_service_requests(n=10000)
    requests.to_csv(f"{output_dir}/service_requests.csv", index=False)
    print(f"  {len(requests):,} service requests saved")

    print(f"\nAll data written to {output_dir}/")
    return incidents, requests, agents


if __name__ == "__main__":
    base = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    generate_all(os.path.join(base, "data", "sample"))
