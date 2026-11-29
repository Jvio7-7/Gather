# STEP 77: Attach the issued .ca ACM certificate to the existing CloudFront distribution.
# Replaces the temporary settings from STEP 76C.
custom_domain       = "www.gather-up.ca"
acm_certificate_arn = "arn:aws:acm:us-east-1:695803764710:certificate/a0d3b260-b4be-4016-ad34-2ef9cb764d3c"
