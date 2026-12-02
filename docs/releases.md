# Releases

Two things in this repository are released and consumed by version: the
Terraform modules and the prescaling exporter image.

## Terraform modules

### How environments consume modules

Each environment chooses where its units load modules from, in `env.hcl`:

```hcl
modules_version = "local"            # dev: the modules in this checkout
modules_version = "modules-v1.2.0"   # staging, prod: a git tag
```

`live/context.hcl` turns that into the unit's `terraform.source`:

| `modules_version` | Source |
|---|---|
| `local` | `<repo>/modules//network` |
| `modules-v1.2.0` | `git::https://github.com/rrochati/platform-lab.git//modules/network?ref=modules-v1.2.0` |

Dev iterates on `main` (or a branch). Prod stays on a tag until someone moves
it on purpose, so a module change reaches prod only through a reviewed edit
to prod's `env.hcl`.

All modules are released together under one tag. They are versioned as a set
because the units compose them (`platform-addons` calls `karpenter`,
`prescaling` and the others by relative path), so a tag is always a
combination that was tested together.

### Version numbers

Tags follow semantic versioning, `modules-vMAJOR.MINOR.PATCH`:

| Change | Bump | Examples |
|---|---|---|
| Inputs removed or renamed, resources replaced, state moves needed | MAJOR | rename a variable; change a resource's address without a `moved` block |
| Backwards-compatible features | MINOR | new optional input, new add-on behind a switch |
| Fixes with no interface change | PATCH | a bug in a chart template; a bumped add-on version |

Bumping a pinned EKS add-on version is a PATCH (or MINOR for a large jump).
It reaches prod only when prod moves to that tag.

### Cutting a release

1. Merge the change to `main` and let dev run it for a while (`local`).
2. Add an entry to [`modules/CHANGELOG.md`](../modules/CHANGELOG.md).
3. Tag `main` and push the tag:

   ```bash
   git switch main && git pull
   git tag -a modules-v1.1.0 -m "modules v1.1.0"
   git push origin modules-v1.1.0
   ```

4. Move an environment to it: set `modules_version` in its `env.hcl`, then
   plan every unit before applying:

   ```bash
   cd live/<account>/<region>/<env>
   terragrunt run-all plan
   ```

Never move or delete a pushed tag. Fix forward with a new version.

## Prescaling exporter image

The exporter lives in `apps/prescaling-exporter` (code, tests, Dockerfile).
[`.github/workflows/prescaling-exporter.yml`](../.github/workflows/prescaling-exporter.yml):

| Event | What runs |
|---|---|
| Pull request, push to `main` | Unit tests; image built for `linux/amd64` and `linux/arm64`, not pushed |
| Tag `prescaling-exporter-vX.Y.Z` | Same, then pushes `ghcr.io/rrochati/prescaling-exporter:X.Y.Z` |

### Publishing a version

```bash
git switch main && git pull
git tag -a prescaling-exporter-v0.1.0 -m "prescaling-exporter 0.1.0"
git push origin prescaling-exporter-v0.1.0
```

**Once, after the first publish:** GHCR creates the package as private. Make
it public in GitHub (your profile → Packages → `prescaling-exporter` →
Package settings → Change visibility), or the nodes can't pull it without a
pull secret.

### Deploying a version

The image tag is pinned per cluster in its `platform/terragrunt.hcl`:

```hcl
prescaling_exporter_image_tag = "0.1.0"
```

The module also has a default (the version tested with that module release),
which applies when a cluster doesn't set one. Change the tag, then apply the
`platform` unit.

### Local build

```bash
cd apps/prescaling-exporter
python3 -m unittest discover -s tests
docker build -t prescaling-exporter:dev .
```

The container exits outside a cluster: it needs `KUBERNETES_SERVICE_HOST` and
a service account token to list HPAs.
