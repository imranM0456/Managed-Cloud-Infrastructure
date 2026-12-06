
variable "location" {
  description = "Azure region for the infrastructure lab"
  type        = string
  default     = "australiaeast"
}

variable "resource_group_name" {
  description = "Name of the infrastructure lab resource group"
  type        = string
  default     = "rg-azure-infra-lab"
}



variable "deployment_user_object_id" {
  description = "Object ID of the user managing Key Vault secrets"
  type        = string
  default     = "ab4e2120-d384-4704-9d7f-5789d66b2162"
}