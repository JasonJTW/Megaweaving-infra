# What separates a benchmark tier from a production tier

`modules/tier` is the S1 tier, defined once. `envs/bench` and `envs/prod-tier`
are the same module under different variables. Nothing about the topology,
instance sizing, or database configuration is restated in either root — if a
value is not in the table below, both tiers get it from the module default and
cannot drift apart.

## Values that differ

| Variable | `envs/bench` | `envs/prod-tier` | Why it differs |
| --- | --- | --- | --- |
| `is_benchmark` | `true` | `false` | Tags every resource `Benchmark=true`, so an idle tier can never be mistaken for production |
| `create_load_generator` | `true` (from `is_benchmark`) | `false` | Nothing in production generates synthetic traffic |
| `db_apply_immediately` | `true` | `false` | Waiting on a maintenance window stalls a benchmark round; an unscheduled production reboot is an outage |
| `db_backup_retention_period` | `0` | `7` | A destroyed benchmark tier must leave nothing billable behind |
| `db_deletion_protection` | `false` | `true` | The benchmark tier is destroyed after every round |
| `db_skip_final_snapshot` | `true` | `false` | A final snapshot of benchmark fixtures is cost with no value |
| `db_name` / `db_username` | `megaweave_benchmark` / `benchmark` | `megaweave` / `megaweave` | Matches the names `docker-compose.benchmark.yml` uses locally |
| `vpc_cidr` and subnet CIDRs | `10.20.0.0/16` | `10.30.0.0/16` | Distinct ranges, so the two could be peered later without renumbering |
| backend `key` | `bench/terraform.tfstate` | `prod-tier/terraform.tfstate` | Separate state is what makes `terraform destroy` on the benchmark unable to reach production |

## Values that are deliberately the same

Instance types (`c7i.xlarge`, `m7i.large`), `db.m7g.large`, MySQL `8.0.46`,
gp3 100 GB / 3000 IOPS, the AZ pinning, the SSM-only access model, the
security-group graph, and every entry in `db_parameters`. These are the tier.
Changing one of them in production without changing it in the benchmark is
exactly the drift this module exists to prevent.

One caveat on storage: RDS only accepts an explicit gp3 IOPS or throughput
value at 400 GiB and above. At the S1 size of 100 GiB, gp3 is fixed at exactly
the specified 3000 IOPS and 125 MiB/s, so the tier reports those figures in the
`db_storage_profile` output instead of sending them, and refuses any other
value rather than failing at apply time.

## What the tier deliberately does not have

No load balancer, no multi-AZ, no read replicas. #28 puts all three out of
scope: they are launch decisions, not benchmark requirements, and none of them
is needed to measure the application. The benchmark runner addresses the API
directly precisely so that a measurement describes the application rather than
an intermediary.

They are absent rather than switched off — there is no `enable_load_balancer`
variable to forget. When production actually moves onto this tier, whichever of
them it needs gets added to the module then, against the requirement that
exists at that point. Note that adding one changes what an existing benchmark
number means: a round measured single-AZ with no balancer should be re-measured
before a claim is made about a tier that has either.

## Database parameters, and why they are set explicitly

`var.db_parameters` names every MySQL setting that affects comparability with
`docker-compose.benchmark.yml`. RDS defaults differ from the `mysql:8.0`
container defaults in ways that move measured throughput, so nothing that
matters is left inherited:

| Parameter | Value | Source |
| --- | --- | --- |
| `time_zone` | `UTC` | container `--default-time-zone=+00:00` |
| `max_allowed_packet` | `67108864` | container `--max_allowed_packet=64M` |
| `character_set_server` / `collation_server` | `utf8mb4` / `utf8mb4_0900_ai_ci` | `mysql:8.0` defaults, pinned |
| `max_connections` | `151` | `mysql:8.0` default, pinned |
| `transaction_isolation` | `REPEATABLE-READ` | `mysql:8.0` default, pinned |
| `innodb_flush_log_at_trx_commit` | `1` | `mysql:8.0` default, pinned |
| `innodb_redo_log_capacity` | `104857600` | `mysql:8.0` default, pinned |
| `sql_mode` | `mysql:8.0` default string | pinned, because RDS has changed this default before |
| `innodb_flush_method` | `O_DIRECT` | RDS default, pinned (static: needs a reboot) |
| `performance_schema` | `1` | required by Performance Insights (static: needs a reboot) |

Two differences from the container are intentional and cannot be removed:

- **`innodb_buffer_pool_size`.** The container leaves MySQL's 128 MB default;
  RDS sizes it from instance memory. The tier keeps the RDS sizing, because the
  point of the tier is to describe the hardware MegaWeaving would actually run.
  A local number and a tier number will differ on any buffer-pool-sensitive
  query, and that difference is the measurement, not an error.
- **`innodb_flush_method`.** The container flushes through the page cache; RDS
  uses `O_DIRECT` on EBS. There is no setting that makes a local disk and a
  gp3 volume behave alike.

Both are recorded in the `db_parameters` output so a result artifact carries
them and stays interpretable after the tier is destroyed.
