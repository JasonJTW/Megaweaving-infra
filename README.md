# Megaweaving-infra

Terraform for MegaWeaving. Four roots, four states, one tier module.

```
modules/tier/      the S1 tier: VPC, SSM-only compute, RDS MySQL
  tests/           plan-level tests against a mocked provider (offline)
envs/prod/         CDN, DNS, storage, image-resizer Lambda   → prod/terraform.tfstate
envs/bench/        ephemeral S1 benchmark tier               → bench/terraform.tfstate
envs/prod-tier/    production S1 tier, committed, not applied → prod-tier/terraform.tfstate
envs/backup/       off-host database backups, upload-only role → backup/terraform.tfstate
hosts/prod/        files installed by hand on the current production host
docs/              tier-variables.md
```

Every root is a separate state in
`s3://megaweaving-terraform-state-462457677414`. `terraform destroy` in
`envs/bench` reads and writes only `bench/terraform.tfstate`; it has no way to
reach a production resource, because it has never held one.

## The tier module

`modules/tier` is the S1 launch tier — the deployment MegaWeaving intends to
run after launch — expressed once:

| Role | Instance | Contents |
| --- | --- | --- |
| app | `c7i.xlarge` | API container, worker container |
| data | `m7i.large` | redis-cache, redis-queue, redis-vector |
| database | RDS MySQL 8.0.46, `db.m7g.large`, gp3 100 GB / 3000 IOPS | Posts, Items, Weaves |
| load | `c7i.large` | benchmark runner only, benchmark tier only |

No load balancer, no multi-AZ, no read replicas: #28 puts those out of scope as
launch decisions. The runner addresses the API directly, so a measurement
describes the application rather than an intermediary.

One VPC in `ap-east-2`. Two private subnets, because RDS requires a subnet
group spanning two AZs even for a single-AZ instance; all compute is pinned to
the first so a run never measures cross-AZ latency. Egress through a single NAT
gateway. No key pairs, no inbound rule from the internet, and no public IPs:
instances are operated through SSM Session Manager. Security groups reference
each other rather than CIDR ranges.

Burstable instance families are excluded deliberately — CPU credits exhaust
during a sustained measurement window and make a run unrepeatable.

`docs/tier-variables.md` lists every variable that differs between the
benchmark tier and the production tier, and why each MySQL parameter is set
explicitly rather than inherited.

## Running a benchmark round

```sh
cd envs/bench
cp bench.tfvars.example bench.tfvars   # fill in db_password; *.tfvars is gitignored
terraform init
terraform apply -var-file=bench.tfvars

terraform output -raw runner_env_file   # host lines for the AWS benchmark.env
terraform output api_target_url         # the runner's --target
terraform output instance_ids           # aws ssm start-session --target <id>
```

After the round:

```sh
terraform destroy -var-file=bench.tfvars
```

Destroying leaves nothing billable: no automated backups are retained, no final
snapshot is taken, and the NAT gateway and its Elastic IP go with the VPC.

## Tests

```sh
cd modules/tier
terraform init -backend=false
terraform test
```

The tests use `mock_provider`, so they make no AWS calls and need no
credentials. They assert the topology, the S1 sizing, the SSM-only access
model, the explicit database parameters, that the benchmark tier is
destroyable to zero, and that the production variant differs by variables
alone.

## Production

`envs/prod` holds the resources that were already live: the assets and
thumbnails buckets, the staging bucket, the CloudFront distribution, the ACM
certificate and Route 53 records, and the image-resizer Lambda. Its backend key
is unchanged, so moving the files into `envs/prod/` recreated nothing.

One exception, once: `aws_lambda_layer_version.sharp` records the *string*
passed as `filename`, and that string was a path relative to the old root. A
layer version's `filename` is ForceNew, so the first apply after the move
republishes the layer — as `sharp-layer:2`, from byte-identical code
(`code_sha256` is unchanged), with the function updated in place and version 1
then removed. Nothing else in the root plans a diff, and the path is stable
from here on.

`envs/prod-tier` is committed but has never been applied — the compute and
database half of production is still the hand-made soft-launch box. It exists
so the tier that gets benchmarked and the tier that gets deployed come from the
same module.
