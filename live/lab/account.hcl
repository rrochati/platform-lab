# Set account-wide variables. Read by root.hcl (state bucket, allowed account)
# and by _global/bootstrap.
#
# The account ID stays out of git: account.local.hcl (gitignored, copy from
# account.local.hcl.example) sets aws_account_id.
locals {
  account_name = "lab"

  # Home region of this account's state bucket (any region's units use it)
  state_region = "us-east-1"
}
