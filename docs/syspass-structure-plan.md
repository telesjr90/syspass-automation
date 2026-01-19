# sysPass Structure Plan (Flat Categories)

sysPass categories are flat and do not support nested subcategories. To model a
folder-like structure, we split the structure across Clients (region/zone) and
Categories (departments). User Groups define permission boundaries.

## Mapping

Clients (Region/Zone buckets):

- HQ NorthAmerica
- UK_Staff
- DE_Germany_Staff
- PT_Portugal_Staff
- AU_Staff
- Global_Contractors
- Agencies_&_Vendors

Categories (Departments):

- C-Level & Management
- Operations
- Accounting & Finance
- Marketing
- Coach Recruitment
- Coach Success
- Implementation

User Groups (Permission boundaries / leaf nodes):

- Staff_HQ_NorthAmerica
- Staff_UK
- Staff_DE_Germany
- Staff_PT_Portugal
- Staff_AU
- Contractors_Global
- Contractors_Agencies_Vendors

Use one group per leaf permission node. If the organization adds more granular
boundaries (for example, department-level restrictions), add new groups rather
than overloading category names.

## Naming conventions

- Optional sort prefixes: use `01_`, `10_`, etc. when list order matters.
- Keep names ASCII and concise; avoid full path encoding in names.
- Length limits (from sysPass schema):
  - Client name: 100 chars
  - Category name: 50 chars
  - User Group name: 50 chars

## Idempotency expectations

- Treat `config/syspass-structure.json` as the source of truth.
- Create missing entries, skip existing ones, and match by exact name.
- Avoid duplicate names; rename intentionally (delete + recreate if needed).
