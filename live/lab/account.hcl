# Account "lab". The account ID stays out of git: account.local.hcl
# (gitignored, copy from account.local.hcl.example).
locals {
  name = "lab"

  # Home region of this account's state bucket (any region's units use it)
  state_region = "us-east-1"
}
