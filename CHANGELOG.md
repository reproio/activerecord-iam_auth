# Changelog

## 0.1.1 (2026-12-24)

- Retry the default credential chain up to 4 times, with jitter and for at most 7.5 seconds of waiting, when the container credentials endpoint of ECS or EKS fails. `instance_profile_credentials_retries` in `Aws.config` takes precedence
- Do not request credentials just to find the region of the AWS SDK
- Do not block registered credentials providers while the default one is being resolved

## 0.1.0 (2026-12-22)

- Initial release
