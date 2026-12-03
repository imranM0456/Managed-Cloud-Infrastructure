# Azure Tier 1 — Networking & Identity
## 12-Week Depth Module

**Owner:** Imran
**Duration:** 12 weeks (~4–5 hrs/week, ~55 hrs total)
**Prereq:** Active Azure subscription (free account or pay-as-you-go sandbox)
**Budget cap:** AUD $80 total (see Cost Control below)
**Purpose:** Build the Azure depth that (a) a CTO is personally accountable for,
(b) a $999/mo managed-cloud client is paying for, and (c) interviewers probe hardest.

---

## The Rules

1. **Artifact rule.** Every week produces one of: a repo, a one-page findings/decision doc,
   or a change in your actual job. No artifact = entertainment, not study.
2. **Destroy after every lab.** `az group delete -n <rg> --yes --no-wait`. Assume nothing is free.
3. **Free-tier first.** If a service costs >$1/hr, either use a trial, deploy for <2 hrs, or
   design-and-document instead of deploy.
4. **Offline-first.** Download Microsoft Learn modules and lab guides when bandwidth is good.
   Study offline. Deploy when you have a stable window.

---

## Cost Control (read before Week 1)

| Service | Cost trap | Mitigation |
|---|---|---|
| Azure Firewall (Std) | ~$900/mo | **Do not deploy.** Use Basic tier for <2 hrs, or a Linux NVA, or design-only |
| Azure Bastion | ~$0.19/hr (~$140/mo) | Use a jumpbox VM (B1s) + NSG, or Cloud Shell + `az ssh` |
| VPN Gateway | ~$0.04–0.36/hr | Deploy, test, delete same session |
| Private DNS zones | ~$0.50/zone/mo | Cheap — fine |
| Private Endpoints | ~$0.01/hr each | Cheap — fine |
| VMs (B1s) | ~$0.01/hr | Fine, delete same day |
| Entra ID P1/P2 | ~$6–9/user/mo | Use **Microsoft 365 Developer tenant** (free, renewable) or 30-day trial |

**Hard rule:** set a **$30 budget alert** on the subscription in Week 1 before touching anything.

---

## Week-by-Week

### WEEK 1 — Foundations & guardrails

**Objective:** Safe sandbox, cost alerts, baseline architecture literacy.

- [ ] Create resource group `rg-tier1-lab` in one region (australiaeast or westeurope)
- [ ] Set budget alert: $30/month, alerts at 50/80/100%
- [ ] Enable Azure Advisor + cost analysis; screenshot baseline
- [ ] Read: Azure Well-Architected — **Security** and **Reliability** pillars (download PDF)
- [ ] Read: Azure CAF — *Network topology and connectivity* (design area)

**Artifact:** `00-setup.md` — subscription ID (redacted), budget config, baseline cost screenshot.
**Checkpoint:** Can you state the five Well-Architected pillars and which one you're weakest on?

---

### WEEK 2 — VNets, subnets, NSGs

**Objective:** Understand segmentation and why NSGs are not a security boundary.

- [ ] Deploy VNet `vnet-hub` (10.0.0.0/16) with subnets: `snet-app` (/24), `snet-data` (/24), `snet-mgmt` (/24)
- [ ] Deploy VNet `vnet-spoke1` (10.1.0.0/16) with `snet-workload` (/24)
- [ ] Deploy 2× B1s Linux VMs, one per VNet, no public IP
- [ ] Create NSGs: deny-all-inbound baseline, allow SSH only from `snet-mgmt`
- [ ] Test: confirm SSH blocked from internet, allowed from mgmt subnet (use Cloud Shell + `az ssh` or jumpbox)
- [ ] Enable NSG flow logs → Storage account

**Artifact:** `01-network-baseline.md` — topology diagram (draw.io), NSG rule table, one finding about
what NSGs *cannot* do (no L7, no egress inspection, no central policy).

**Checkpoint:** Explain why NSGs alone fail a PCI/ISO audit.

---

### WEEK 3 — Peering, UDRs, hub-spoke

**Objective:** Route traffic deliberately. Understand why hub-spoke exists.

- [ ] Peer `vnet-hub` ↔ `vnet-spoke1` (both directions, allow forwarded traffic)
- [ ] Add UDR on `snet-workload` forcing 0.0.0.0/0 → NVA IP
- [ ] Deploy a B1s Linux VM as NVA in `snet-app`: enable `net.ipv4.ip_forward=1`, configure iptables MASQUERADE
- [ ] Verify egress from spoke goes through NVA (check `tcpdump` or connection logs)
- [ ] Break it deliberately: remove `allow forwarded traffic` on peering → observe failure → fix

**Artifact:** `02-routing.md` — UDR table, NVA config, the failure you created and how you diagnosed it.
**Checkpoint:** Difference between system routes, UDRs, and BGP-propagated routes — and precedence order.

---

### WEEK 4 — Private Endpoints & Private DNS *(core week)*

**Objective:** The #1 startup Azure failure mode. This is your auditor's domain.

- [ ] Deploy Storage account + Key Vault, both **public access disabled**
- [ ] Create Private Endpoints in `snet-data` for both
- [ ] Create Private DNS Zones: `privatelink.blob.core.windows.net`, `privatelink.vaultcore.azure.net`
- [ ] Link DNS zones to both VNets
- [ ] Deploy a test VM in `snet-workload`; resolve the storage FQDN → confirm private IP
- [ ] Test from **outside** the VNet → confirm resolution fails (this is correct behaviour)
- [ ] Break it deliberately: unlink the DNS zone → observe `NXDOMAIN` or public IP → fix
- [ ] Break it again: delete the A record → observe → fix

**Artifact:** `03-private-endpoint-findings.md` — this is the **first draft of your auditor's
findings report**. Include: resolution path diagram, the two failure modes you reproduced,
the exact `nslookup`/`dig` output for each state.

**Checkpoint (self-assessment, week 4):**
- [ ] Can you explain the difference between a Private Endpoint and a Service Endpoint?
- [ ] Can you explain why `privatelink.<service>.<domain>` naming matters?
- [ ] Can you diagnose "private endpoint created but app still resolves public IP" in under 10 min?
- [ ] Do you know what `dnsConfig` on a private endpoint group does?

**If any box is unchecked → repeat Week 4. Do not proceed.**

---

### WEEK 5 — DNS architecture at scale

**Objective:** Design DNS for multi-VNet, multi-subscription, hybrid.

- [ ] Deploy Azure DNS Private Resolver (or design-only if cost concern — ~$0.10/hr)
- [ ] Configure conditional forwarding: on-prem-style domain → Resolver inbound endpoint
- [ ] Design (document only): central DNS in hub subscription, spoke VNets use `168.63.129.16`
- [ ] Document the three DNS resolution patterns: Azure-provided, custom (AD DNS), Private Resolver
- [ ] Read: *Name resolution for resources in Azure virtual networks*

**Artifact:** `04-dns-architecture.md` — target-state DNS design for a 3-subscription landing zone.
**Checkpoint:** Where does DNS break first in a hub-spoke with a firewall? (Answer: DNS proxy setting.)

---

### WEEK 6 — Egress control & network security

**Objective:** Control what leaves. Understand the firewall decision.

- [ ] Deploy Azure Firewall **Basic** tier (or Std for <2 hrs) in `vnet-hub`
- [ ] Route spoke egress through firewall via UDR
- [ ] Create application rule: allow `*.microsoft.com`, deny all else
- [ ] Test: `curl` to allowed vs denied destination from spoke VM
- [ ] Enable DNS proxy on firewall; repoint spoke DNS to firewall private IP
- [ ] **Delete firewall same day. Screenshot everything first.**

**Artifact:** `05-egress-control.md` — rule collection design, cost of the firewall at 3 tiers,
and a recommendation: *at what client size does Azure Firewall become justified vs NSG+NVA?*

**Checkpoint:** You should be able to price egress control for a 5-person startup and defend it.

---

### WEEK 7 — Entra ID foundations

**Objective:** Identity is the real perimeter.

- [ ] Use **Microsoft 365 Developer tenant** (free) or Entra ID P2 trial
- [ ] Create 5 test users, 3 groups (security), 1 dynamic group
- [ ] Configure: SSPR, MFA (conditional access if P1 available)
- [ ] Explore: users vs groups vs service principals vs managed identities — write the comparison table
- [ ] Review sign-in logs; identify one anomaly pattern

**Artifact:** `06-identity-model.md` — the four identity types, when to use each, and why
service principals with secrets are an anti-pattern.

**Checkpoint:** Explain the difference between an app registration, an enterprise app, and a
service principal — in one sentence each, to a non-technical person.

---

### WEEK 8 — RBAC design & least privilege

**Objective:** Design access a CTO can defend in an audit.

- [ ] Map scope hierarchy: Management Group → Subscription → RG → Resource
- [ ] Assign built-in roles at each scope; test inheritance
- [ ] Create a **custom role**: "VM Restart Operator" (read + `virtualMachines/restart/action`)
- [ ] Test: confirm the custom role cannot do anything else
- [ ] Create Management Group structure (design-only): Platform / Landing Zones / Sandbox
- [ ] Document deny assignments (blueprints/managed apps) vs role assignments
- [ ] Design least-privilege model for a 5-person startup: who gets what, at which scope

**Artifact:** `07-rbac-design.md` — **this is a portfolio piece.** A real least-privilege model
for a small SaaS company, with a role matrix table.

**Checkpoint (self-assessment, week 8):**
- [ ] Can you explain why `Owner` at subscription scope is almost always wrong?
- [ ] Can you design access for a contractor who needs read-only for 2 weeks?
- [ ] Do you know what a managed identity removes from your architecture? (Secrets.)
- [ ] Can you explain PIM eligible vs active assignments?

**If any box is unchecked → repeat Weeks 7–8.**

---

### WEEK 9 — Managed identities & Key Vault

**Objective:** Kill secrets. This is what separates mature from amateur Azure.

- [ ] Deploy App Service (free F1 tier) with **system-assigned managed identity**
- [ ] Grant MI `Key Vault Secrets User` on a Key Vault
- [ ] App reads secret via `DefaultAzureCredential` — no connection string anywhere
- [ ] Add **user-assigned MI**; compare the two; document when to use which
- [ ] Enable Key Vault soft-delete + purge protection; test recovery
- [ ] Audit: `az keyvault secret list` — confirm zero secrets in app settings

**Artifact:** `08-managed-identity.md` — before/after architecture, the credential flow,
and a "secrets anti-patterns" list for client assessments.

**Checkpoint:** Can you explain workload identity federation and why it beats client secrets?

---

### WEEK 10 — Conditional Access & PIM

**Objective:** Govern privileged access. (Requires P1/P2 — use developer tenant.)

- [ ] Create conditional access policies: require MFA for all admins, block legacy auth,
  require compliant device for portal access
- [ ] Configure PIM: make yourself eligible for `Contributor`, activate for 1 hr with justification
- [ ] Configure access reviews: quarterly review of a group
- [ ] Review audit logs + PIM activation history
- [ ] Design (document): break-glass account process, emergency access policy

**Artifact:** `09-privileged-access.md` — CA policy set + PIM config + break-glass runbook.
**Checkpoint:** What happens if you lock yourself out with a CA policy? (Know the answer cold.)

---

### WEEK 11 — Security posture & Defender

**Objective:** Know what an audit will find.

- [ ] Enable Microsoft Defender for Cloud (free tier); review Secure Score
- [ ] Review the top 10 recommendations on your lab subscription
- [ ] Enable Defender for Storage (30-day trial); simulate a public-access finding
- [ ] Run `az security assessment list`; export
- [ ] Map 5 Secure Score controls → the specific Azure config that satisfies them
- [ ] Build a **client-facing "Azure hygiene checklist"** — 15 items, each with
  `check → risk → fix → effort`

**Artifact:** `10-security-checklist.md` — **this is your assessment product.**
15-item checklist an agency founder can read in 5 minutes and say "yes, do that."

**Checkpoint:** You should be able to run this checklist against any Azure tenant in 2 hours.

---

### WEEK 12 — Synthesis: the auditor

**Objective:** Turn 11 weeks into one shippable artifact.

- [ ] Build the **Private Endpoint & Private DNS Auditor** (read-only, Azure Resource Graph):
  - Detect: PaaS resource with public access enabled
  - Detect: private endpoint exists but no private DNS zone linked
  - Detect: private DNS zone exists but not linked to the workload VNet
  - Detect: DNS zone linked but A record missing
  - Detect: private endpoint in wrong subnet / wrong region
  - Output: JSON + Markdown findings report
- [ ] Run it against your lab; confirm it catches the failures you deliberately created in Week 4
- [ ] Write `README.md` with architecture, detection logic, and limitations
- [ ] Publish to GitHub (no secrets, no subscription IDs)

**Artifact:** `auditor/` repo + `11-findings-report.md` (sample output against lab).

**Final self-assessment:**

| Question | Confidence 1–5 |
|---|---|
| I can design a hub-spoke network for a 3-subscription landing zone | |
| I can diagnose any private endpoint / private DNS failure in <15 min | |
| I can design least-privilege RBAC for a 10-person company | |
| I can explain managed identity vs service principal to a founder | |
| I can run a 15-point Azure hygiene assessment in 2 hours | |
| I can price egress control and defend the recommendation | |
| I can explain conditional access + PIM to an auditor | |

**Any score ≤3 → that's the topic for the next 2 weeks. Don't move to Tier 2.**

---

## Artifact Index (the portfolio)

| # | Artifact | Type | Reusable as |
|---|---|---|---|
| 00 | Setup + cost baseline | Doc | — |
| 01 | Network baseline | Doc + diagram | Assessment template |
| 02 | Routing & UDR analysis | Doc | Interview talking point |
| 03 | Private endpoint findings | Doc | **Auditor spec** |
| 04 | DNS architecture | Doc | Client deliverable |
| 05 | Egress control design | Doc | Pricing conversation |
| 06 | Identity model | Doc | Onboarding doc |
| 07 | RBAC design | Doc | **Portfolio piece** |
| 08 | Managed identity | Doc | Security assessment |
| 09 | Privileged access runbook | Doc | Client deliverable |
| 10 | Security checklist | Product | **Assessment product** |
| 11 | Auditor repo + report | Code | **Lead magnet** |

---

## Interview Questions You Should Now Answer Cold

1. A startup's app can't reach its SQL database after you enabled a private endpoint. Walk me through diagnosis.
2. Design network segmentation for a 20-person SaaS on Azure. Justify the hub-spoke vs flat decision.
3. What's wrong with giving developers `Contributor` at subscription scope?
4. A client has 40 private endpoints and no private DNS zones. What breaks, and in what order?
5. When would you NOT use a private endpoint?
6. Explain managed identity to a non-technical founder in 60 seconds.
7. Azure Firewall is $900/mo. A 5-person startup wants egress control. What do you recommend?
8. How do you prevent a contractor from exfiltrating data over 2 weeks of read access?

---

## Offline / Low-Bandwidth Notes

- Download before you need it: Well-Architected PDFs, CAF design areas, all Microsoft Learn modules for the week.
- Use `az` CLI in Cloud Shell where possible — no local install, no large downloads.
- Lab guides: save as PDF/MHTML. GitHub repos: `git clone --depth 1`.
- Deploy in a single sitting when the connection is stable; document from memory afterwards.
- `az group delete` works fine over slow links — always clean up before you lose connectivity.

---

## Exit Criteria

You are done with Tier 1 when **all** of these are true:

- [ ] Auditor repo is public and runs against a fresh subscription without errors
- [ ] RBAC design doc exists and you'd be comfortable handing it to a client
- [ ] Security checklist has 15 items and you've run it against 2 tenants
- [ ] All final self-assessment scores ≥4
- [ ] Impact log has ≥10 entries from these 12 weeks
- [ ] Total spend ≤ $80

Then, and only then: **AZ-500**, then Tier 2 (Landing Zones & IaC at Scale).