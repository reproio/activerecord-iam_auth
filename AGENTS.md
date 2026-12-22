# AGENTS.md

Notes for agents working on this gem. Usage and options are in [README.md](README.md); this file covers what is easy to break.

This is a public repository. Keep host names, account IDs and other details of the systems that use the gem out of code, tests, commits and issues.

## Design constraints

- **Never keep a token.** `Config#resolve` returns a new Hash and leaves the given one alone. If the token got into the adapter's own config, reconnections would log in with an expired one. `reconnect: true` is rejected for the same reason.
- **Never let a token travel in cleartext silently.** `disabled` and `preferred` are rejected, and a configured CA must not be downgraded to `required`.
- **Hook `new_client`.** Both first connections and reconnections go through it, and it has the same shape in Rails 7.2, 8.0 and 8.1.
- **No Railtie.** The ridgepole CLI and similar tools load Active Record without Rails and only `--require` the gem. Everything is hooked with `ActiveSupport.on_load`.
- **Sign for the RDS endpoint, not for the address connected to.** RDS denies tokens signed for a CNAME or a tunnel. That is what `iam_auth.endpoint` is for.
- **Keep the credentials provider for the life of the process.** It caches and refreshes credentials itself; one per connection would hit the metadata endpoint each time.
- **Do not add aws-sdk-rds as a runtime dependency.** `TokenGenerator` needs only aws-sigv4. aws-sdk-rds is for the tests.
- **Do not use `MYSQL_PWD` for the command line clients.** It is deprecated; the token goes in `--password=`.

## Differences between Rails versions

- The mapping of config keys to CLI arguments can only be reused from 8.1 on, so `CliOptions` has its own.
- `ActiveRecord.database_cli` does not exist in 7.2.
- `prepare_command_options` of `MySQLDatabaseTasks` is a private method. Check it, `dbconsole` and `new_client` before widening the `activerecord` version constraint.

## Differences between client libraries

mysql2 may be built with either library, and the `mysql` command may come from either vendor. Test both.

| | MySQL | MariaDB |
|---|---|---|
| `required`, server without TLS | Refuses to connect | Connects in cleartext without an error |
| `verify_ca`, server without TLS | Refuses to connect | Connects in cleartext without an error |
| CA configured | `verify_ca` does not check the host name | The host name is always checked |
| CLI option for TLS | `--ssl-mode=` | `--ssl`; `--ssl-mode` is an error |
| CLI certificate verification | Off with `REQUIRED` | On by default, needs `--skip-ssl-verify-server-cert` to turn off |

- Hence `ensure_encrypted!` and the replacement of `verify_ca` by `verify_identity` for MariaDB. Each has a test that fails only with the MariaDB library, so a green run with libmysqlclient says nothing about them.
- `ensure_encrypted!` runs after the login. It stops the connection from being used, but the token has already been sent.
- trilogy supports `mysql_clear_password` from 2.8.0.

## Tests

```console
$ bundle exec rubocop
$ bundle exec rspec                                                    # unit tests
$ MYSQL_PORT=13306 MYSQL_NO_TLS_PORT=13307 bundle exec rspec           # plus compose.yml
```

- Groups tagged `:mysql` and `:emulator` are **skipped without a message** unless `MYSQL_PORT` / `AWS_ENDPOINT_URL` is set. Check the number of examples before calling the suite green.
- The `:mysql` tests use password users with a stubbed token generator. Only the `:emulator` tests log in with a real IAM token, on [AWS Emulator](https://github.com/aws/aws-emulator).
- The emulator returns `127.0.0.1:<port>` as the endpoint. It does not cover the names of real RDS endpoints, such as the inference of the region.
- Do not run two suites at once against the same servers. They recreate the same database user and break each other.
- Switch Rails with `RAILS_VERSION="~> 7.2.0" bundle update`. `Gemfile.lock` is not committed.
- If bundler picks up another project's Gemfile, look for that project's binstubs in `PATH` and for `BUNDLE_GEMFILE`.

## Conventions

- Code, comments, documents and commit messages are in English.
- Comments give the reason for something surprising, not a description of the code.
- Update README.md and CHANGELOG.md together with user-visible changes.

## Releases

- **Get the maintainer's explicit approval before assigning a new version number.** This covers changing `ActiveRecord::IamAuth::VERSION`, creating or pushing a tag, creating a GitHub release and `gem push`. Approval of a code change is not approval of a release.
- Until then, list changes under `## Unreleased` in CHANGELOG.md. A version may be proposed, but not applied.
- Never move a published tag: applications refer to it from their Gemfile.
