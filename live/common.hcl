# Set project-wide variables, shared by every account, region, environment
# and cluster. Read with find_in_parent_folders("common.hcl").
locals {
  project = "platform-lab"

  # Where units fetch modules from when they pin a release tag
  # (base_source_url in _envcommon/*.hcl)
  modules_repo = "https://github.com/rrochati/platform-lab.git"
}
