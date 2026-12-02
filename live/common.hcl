# Settings shared by every account, region, environment and cluster.
locals {
  project = "platform-lab"

  # Where units fetch modules from when an environment pins a release tag
  modules_repo = "https://github.com/rrochati/platform-lab.git"
}
