# Moderation and creator safety

## Limits and decisions

- Old clients may still write `username` directly. The registry can drift until rules refuse direct writes. That is an owner decision.
- The username suffix runs once at profile creation. Two profiles created at the same moment can both pass the check.
- `nameLower` fills in when a profile next changes. Old profiles have none until then.
- The Wall of the Day wall pick uses a random offset, because wall doc ids are not random and a start-at pick would be biased.
- The report hold counts reports of walls only. It does not scan images (no SafeSearch).
- A report with reason `blocked` skips the admin push and also the webhook for that report.
- `sweepOpenReports` supports the 24 hour review promise in the terms. Do not lengthen its 12 hour escalation without changing the terms.
