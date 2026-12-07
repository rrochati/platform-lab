# Storage and workload IAM

Applications store data in S3 buckets, and each workload gets its own IAM
role with only the access it needs. Pods get the role through **EKS Pod
Identity**, so no access keys are stored in Kubernetes.

```
live/lab/us-east-1/dev/
├── storage/
│   └── media/                    # bucket: platform-lab-dev-media-<account>-<region>
└── clusters/media-app/
    └── workloads/
        └── media-app/            # role for service account media-app/media-app: read storage/media published/
```

## Why buckets live outside the clusters

- **Lifecycle.** Data outlives clusters. Destroying or rebuilding
  `clusters/media-app` never touches `storage/`.
- **Ownership.** A bucket belongs to the data, not to one application.
  `media` is read by media-app and will be written by another application,
  which may run on a different cluster or outside EKS entirely.
- **Naming.** A bucket is named after its content (`media`), not after its
  consumer.

The access, on the other hand, belongs to the workload. It lives with the
cluster the workload runs on, in `clusters/<cluster>/workloads/<workload>/`,
and refers to buckets through `dependency` blocks.

## Bucket defaults (`modules/s3-bucket`)

| Practice | How |
|---|---|
| No public access | Block Public Access (all four settings) |
| No ACLs | Object Ownership `BucketOwnerEnforced`: the bucket owner owns every object |
| Encryption at rest | SSE-S3 by default. SSE-KMS only if a key policy must also gate access, since KMS costs per key and per request |
| Encryption in transit | Bucket policy denies requests without TLS and with TLS older than 1.2 |
| Recovery | Versioning on. Previous versions expire after `noncurrent_version_days` (30 in dev) |
| Cleanup | Incomplete multipart uploads are aborted after 7 days. `expire_prefixes` expires short-lived prefixes (`tmp/` after 1 day) |
| Cost | `intelligent_tiering = true` for large media with unpredictable access (off by default) |
| Unique, predictable names | `<project>-<env>-<bucket>-<account>-<region>` |
| Private network path | S3 gateway endpoint in the `internal` VPC (free). Traffic stays on the AWS network, and bucket policies can require it with `aws:SourceVpce` |
| Lab destroy | `force_destroy = true` only in dev, so "destroy everything" also removes non-empty buckets |

Not enabled, by choice:
- **Access logging and CloudTrail data events** cost money per request.
  Enable them when audit is a requirement.
- **Object Lock** is only for compliance (WORM).
- **A bucket policy that allows only named roles** is tempting but easy to
  lock yourself out with. In a single account, identity-based policies
  already decide access.

## Per-workload access (`modules/workload-identity`)

One unit per workload, that is, per namespace and service account pair. It
creates:

- An **IAM role** that only EKS Pod Identity can assume. The trust policy is
  limited to this account (`aws:SourceAccount`) and this cluster
  (`aws:SourceArn`), which prevents the confused-deputy problem.
- **Least-privilege S3 statements** for each bucket entry:

  | `access` | Actions on `<bucket>/<prefix>*` |
  |---|---|
  | `read` | `GetObject`, `GetObjectVersion` |
  | `write` | `PutObject`, `DeleteObject`, `AbortMultipartUpload` |
  | `read-write` | both |

  In every case, `ListBucket` is limited to the prefix with an `s3:prefix`
  condition. There is never an `s3:*` grant.
- A **Pod Identity association** for the namespace and service account. The
  service account needs no annotation. Pods started after the association
  get credentials automatically, through the eks-pod-identity-agent add-on.
- An optional `extra_policy_json` for permissions beyond S3 (SQS, Secrets
  Manager, and so on).

media-app is a consumer: it reads what is ready to serve, and nothing else.

```hcl
s3_buckets = [
  { arn = dependency.media_bucket.outputs.bucket_arn, prefix = "published/", access = "read" },
]
```

### Adding the writer later

Create `clusters/<cluster>/workloads/<writer>/` by copying `media-app/`. Set
its namespace and service account, and give it write access:

```hcl
s3_buckets = [
  { arn = dependency.media_bucket.outputs.bucket_arn, prefix = "incoming/", access = "write" },
]
```

If the writer doesn't run on EKS (Lambda, ECS, CI), it gets a role of its own
with the same kind of policy. The bucket unit stays the same.

## Prefixes

A prefix works like a folder in the key, such as `published/video/123.mp4`.
The layout is defined before the writer exists, because three things hang off
it:

- **Permissions**: each workload is limited to its prefixes.
- **Lifecycle rules**: for example, expire `incoming/` after 7 days but keep
  `published/` forever.
- **Listing and reports**: S3 Inventory, storage metrics and costs can all be
  filtered by prefix.

Keys are organized by **stage of the data**, not by application. Who writes
and who reads follows from the stage:

| Prefix | Content | Writes | Reads |
|---|---|---|---|
| `incoming/` | Originals as uploaded | the writer (ingest) | the processor, if any |
| `published/` | Ready to serve (renditions, thumbnails) | the writer or processor | **media-app** |
| `tmp/` | Scratch, partial work | the processor | the processor (lifecycle: expire in 1 day) |

The layout is written down in `storage/media/terragrunt.hcl`, next to the
`tmp/` expiry rule. Inside a stage, group by kind and ID, for example
`published/video/<id>/720p.mp4` and `published/thumbnails/<id>.jpg`.

Avoid per-application prefixes like `media-app/`. They tie the data to its
first consumer, and the second consumer then needs access to "another app's
folder".

Performance is not a reason to add prefixes. S3 scales each prefix to
thousands of requests per second on its own.

## Trying it

```bash
cd live/lab/us-east-1/dev
terragrunt run-all apply            # storage/media and workloads/media-app included

# A test object, written with your own credentials (media-app can't write)
BUCKET=$(cd storage/media && terragrunt output -raw bucket_name)
echo "hello from s3" | aws s3 cp - "s3://$BUCKET/published/hello.txt"

kubectl apply -k manifests/media-app
kubectl -n media-app create configmap media-bucket --from-literal=name="$BUCKET"
kubectl -n media-app wait --for=condition=complete job/s3-access-check --timeout=180s
kubectl -n media-app logs job/s3-access-check
```

Expected output:
- the role `platform-lab-dev-media-app-media-app-media-app`;
- the listing of `published/` and the contents of `hello.txt`;
- four denials: writing to `published/`, listing `incoming/`, listing the
  bucket root, reading from `incoming/`;
- `RESULT: OK`.

Before applying, check a policy with IAM Access Analyzer:

```bash
aws accessanalyzer validate-policy --policy-type IDENTITY_POLICY \
  --policy-document "$(aws iam get-role-policy --role-name <role> --policy-name s3 --query PolicyDocument --output json)"
```
