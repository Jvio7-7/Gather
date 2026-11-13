terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.11"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "main" {
  name     = "${var.project_name}-rg"
  location = var.azure_region
}


resource "azurerm_storage_account" "main" {
  name                     = "${var.project_name}st${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
}

# azure is sometimes slow to make new resources actually readable,
# so give it a bit before anything else tries to use this
resource "time_sleep" "wait_storage" {
  depends_on      = [azurerm_storage_account.main]
  create_duration = "30s"
}

# FC1 = Flex Consumption plan, scales to zero by default

resource "azurerm_service_plan" "main" {
  name                = "${var.project_name}-plan"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = "FC1"
}

# Flex Consumption uses a private Blob container for its package deployments.
resource "azurerm_storage_container" "function_deployments" {
  name                  = "function-deployments"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
  depends_on            = [time_sleep.wait_storage]
}

# Azure Functions Flex Consumption (FC1), Node.js 22.
# Existing Azure SQL, Resource Group, Storage Account and remote state remain intact.
resource "azurerm_function_app_flex_consumption" "main" {
  name                = "${var.project_name}-func-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  service_plan_id     = azurerm_service_plan.main.id

  storage_container_type      = "blobContainer"
  storage_container_endpoint  = "${azurerm_storage_account.main.primary_blob_endpoint}${azurerm_storage_container.function_deployments.name}"
  storage_authentication_type = "StorageAccountConnectionString"
  storage_access_key          = azurerm_storage_account.main.primary_access_key

  runtime_name           = "node"
  runtime_version        = "22"
  instance_memory_in_mb  = 2048
  maximum_instance_count = 50

  site_config {
    application_insights_connection_string = azurerm_application_insights.monitor.connection_string
    cors {
      allowed_origins = ["*"] # Matches current Gather dev config; restrict before public production use.
    }
  }

  app_settings = {
    DB_SERVER          = azurerm_mssql_server.main.fully_qualified_domain_name
    DB_NAME            = azurerm_mssql_database.main.name
    DB_USER            = var.sql_admin_username
    DB_PASSWORD        = var.sql_admin_password
    AWS_BASE_URL       = var.aws_base_url
    JWT_SECRET         = var.jwt_secret
    REPLICATION_SECRET = var.replication_secret
    RECOVERY_SECRET    = var.recovery_secret
  }
}

resource "azurerm_mssql_server" "main" {
  name                         = "${var.project_name}-sql-${random_string.suffix.result}"
  resource_group_name          = azurerm_resource_group.main.name
  location                     = azurerm_resource_group.main.location
  version                      = "12.0"
  administrator_login          = var.sql_admin_username
  administrator_login_password = var.sql_admin_password
}

resource "time_sleep" "wait_sql_server" {
  depends_on      = [azurerm_mssql_server.main]
  create_duration = "30s"
}

resource "azurerm_mssql_database" "main" {
  name        = "gatherdb"
  server_id   = azurerm_mssql_server.main.id
  sku_name    = "Basic"
  max_size_gb = 2
  depends_on  = [time_sleep.wait_sql_server]
}

# lets the Function App reach the SQL server (no fixed outbound IP
# on the default serverless configuration, no fixed outbound IP is assumed)
resource "azurerm_mssql_firewall_rule" "allow_azure_services" {
  name             = "AllowAzureServices"
  server_id        = azurerm_mssql_server.main.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
  depends_on       = [time_sleep.wait_sql_server]
}

resource "azurerm_mssql_firewall_rule" "allow_my_ip" {
  count            = var.sql_admin_ip == "" ? 0 : 1
  name             = "AllowMyIP"
  server_id        = azurerm_mssql_server.main.id
  start_ip_address = var.sql_admin_ip
  end_ip_address   = var.sql_admin_ip
  depends_on       = [time_sleep.wait_sql_server]
}
