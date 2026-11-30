# STEP 82 - Enable the existing recovery trigger; keep all routing settings.
# Preserve the two existing authoritative DNS zones and apex NS records.
zone_name             = "gather-up.ca"
manage_apex_ns        = true
enable_web_routing    = true
enable_api_routing    = true
enable_auto_reconcile = true

# Use a deployment-specific Traffic Manager name to avoid the old project's name.
project_name = "gather-ca-72biva"

# Existing deployed endpoints (hostnames, not URLs).
aws_frontend_domain   = "d3nzov0whmpkee.cloudfront.net"
aws_api_domain        = "5k0dkgh075.execute-api.ap-southeast-1.amazonaws.com"
aws_api_target        = "d-wvxyrjb5n4.execute-api.ap-southeast-1.amazonaws.com"
azure_function_domain = "gather-func-72biva.azurewebsites.net"
