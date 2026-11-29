# Global DNS migration — gather-up.ca

The global root now owns both DNS zones and ACM certificates. Its existing S3
backend/key is unchanged. The first plan must add exactly eight resources:
2 zones, 2 certificates, 4 mirrored validation CNAMEs. No service routing,
health checks, Traffic Manager, recovery Lambda, or apex NS changes yet.

The bootstrap auto.tfvars is a local stage override and is gitignored. Do not
activate later phases until verified. The optional routing code preserves the
previous design; test shared API hostname/TLS against both actual endpoints and
Traffic Manager probe health before enabling traffic. www uses CloudFront only.

For co-hosting, enable manage_apex_ns only after zone creation, then import the
provider-created NS records into aws_route53_record.apex_ns[0] and
azurerm_dns_ns_record.apex_ns[0] before applying. Do not change registrar
nameservers until records have been verified and the registrar limit is known.

Do not apply the retired dns-zones, dns-azure or dns-zones-ca roots. Check their
state/backends and archive their local directories outside terraform once they
are confirmed empty or never applied. Never migrate/overwrite a nonempty state.

Manual GitHub Actions now uses five roots. The global job needs AWS and Azure
OIDC credentials/permissions plus AWS_GLOBAL_TF_VARS_JSON. Keep
GATHER_ENABLE_DNS_STACKS disabled until stage settings and permissions are
reviewed. Update the global and frontend JSON secrets before enabling manual
applies. No deployment secrets are included in this archive.
