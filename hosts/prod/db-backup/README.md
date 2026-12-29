# Nightly database backup

Runs on the production host at 04:00 Taipei time and uploads to the bucket in `envs/backup`:
`daily/` is kept 30 days, `monthly/` one year. The host may only upload.

| File | Installed as |
| --- | --- |
| `megaweave-db-backup`, `db-tools` | `/usr/local/lib/megaweave-db-backup/` |
| the app repo's `scripts/backup-db.sh` | `/usr/local/lib/megaweave-db-backup/scripts/` |
| `megaweave-db-backup.service`, `.timer` | `/etc/systemd/system/` |

`backup-db.sh` is a copy: install it again after changing it in the app repo.

## Set up on a new host

1. Apply `envs/backup`, then attach the instance profile:
   `aws ec2 associate-iam-instance-profile --instance-id <id> --iam-instance-profile Name=megaweaving-prod-host`
2. Install the AWS CLI and create the system user `megaweave-backup` (no login shell).
3. Create the MySQL account `megaweave_backup`@`localhost` with `SELECT, SHOW VIEW, TRIGGER,
   EVENT, LOCK TABLES` on the database and `SHOW_ROUTINE` on `*.*`.
4. Write `/etc/megaweave-db-backup.env` (root, 0600): `DB_HOST=127.0.0.1`, `DB_PORT`, `DB_USER`,
   `DB_PASSWORD`, `DB_DATABASE`, and `KUMA_PUSH_URL` for the missed-backup alert.
5. `systemctl daemon-reload && systemctl enable --now megaweave-db-backup.timer`, run the
   service once and read `journalctl -u megaweave-db-backup`.

## Restore

With administrator credentials, download a file and load it into an empty `utf8mb4` database:
`gunzip -c <file> | mysql --default-character-set=utf8mb4 <db>`. For production, follow the
app repo's `docs/deployment.md`, "Restoring a backup".
