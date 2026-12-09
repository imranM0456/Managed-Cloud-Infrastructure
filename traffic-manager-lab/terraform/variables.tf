variable "resource_group_name" {
  description = "Resource group for the Traffic Manager lab"
  type        = string
  default     = "rg-traffic-manager-lab"
}

variable "primary_location" {
  description = "Primary application region"
  type        = string
  default     = "australiaeast"
}

variable "secondary_location" {
  description = "Secondary application region"
  type        = string
  default     = "australiasoutheast"
}
