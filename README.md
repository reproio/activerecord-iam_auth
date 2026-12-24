# activerecord-iam_auth

[IAM database authentication](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.IAMDBAuth.html) of Amazon RDS and Aurora MySQL for Active Record.

RDS auth tokens are valid for 15 minutes, so a token written to `database.yml` stops working as soon as the process has to reconnect.
This gem generates a new token every time Active Record opens a connection, including reconnections, and passes it to the `mysql2` or `trilogy` adapter as the password.

## Requirements

- Ruby 3.3 or later
- Active Record 7.2, 8.0 or 8.1
- mysql2 0.5, or trilogy 2.8 or later

On the AWS side:

- IAM database authentication is enabled on the DB instance or cluster
- the database user is created with `CREATE USER app IDENTIFIED WITH AWSAuthenticationPlugin AS 'RDS'`
- the IAM principal of the application is allowed `rds-db:connect` on that user

## Usage

```ruby
gem "activerecord-iam_auth"
```

```yaml
production:
  adapter: mysql2 # or trilogy
  host: mydb.cluster-abc.ap-northeast-1.rds.amazonaws.com
  username: app
  database: app
  iam_auth: true
```

`password` is ignored while `iam_auth` is enabled. `false`, an empty value and a missing key all disable it, so it can be switched by an environment variable:

```yaml
  iam_auth: <%= ENV["DATABASE_IAM_AUTH"] %>
```

### Options

```yaml
  iam_auth:
    region: ap-northeast-1
    endpoint: mydb.cluster-abc.ap-northeast-1.rds.amazonaws.com:3306
    credentials: my_provider
```

| Option | Default |
|---|---|
| `region` | The region in the endpoint's name, then the region of the AWS SDK |
| `endpoint` | `host` and `port` |
| `credentials` | The default credential chain of the AWS SDK |

**Set `endpoint` when `host` is not the RDS endpoint itself**, for example when connecting through a tunnel or a DNS alias.
RDS denies tokens that are signed for any other name.

To sign with other credentials than those of the default chain, register a provider in an initializer and refer to it by name:

```ruby
ActiveRecord::IamAuth.register_credentials_provider(
  :my_provider,
  Aws::AssumeRoleCredentials.new(role_arn: "arn:aws:iam::123456789012:role/db", role_session_name: "app"),
)
```

### Retries of the default credentials

In a container of ECS or EKS, the credentials endpoint limits the rate of requests, and many processes that open their first connection at the same time can exceed it.
When the default credential chain finds no credentials although the environment has `AWS_CONTAINER_CREDENTIALS_RELATIVE_URI` or `AWS_CONTAINER_CREDENTIALS_FULL_URI`, this gem retries it up to 4 times.
The waits are random, up to 0.5, 1, 2 and 4 seconds, so they add up to 7.5 seconds at most, not counting the requests themselves. After that, `ActiveRecord::IamAuth::CredentialsError` is raised.

There is no retry in other environments, including EC2 instance profiles, because a missing credential cannot be told from a failed request there.

To let the AWS SDK do the retries instead, configure them. This gem then adds none of its own, and `0` turns them off:

```ruby
Aws.config.update(instance_profile_credentials_retries: 3)
```

The SDK waits without jitter. Credentials providers registered by name are not affected by any of this.

### TLS

The token is sent to the server as is, so the connection has to be encrypted.

| `ssl_mode` | |
|---|---|
| `required` | Encrypts without verifying the certificate. No CA is needed. The default when no CA is configured |
| `verify_ca` | Verifies the certificate. The default when `sslca` (mysql2) or `ssl_ca` (trilogy) is set |
| `verify_identity` | Verifies the certificate and the host name |
| `disabled`, `preferred` | Rejected |

`required` protects from eavesdropping but not from a server that impersonates the database: such a server receives a token that is valid for 15 minutes.
Prefer the `verify_*` modes with the [RDS certificate bundle](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html) when the network is not trusted.

When mysql2 is built with MariaDB Connector/C:

- a configured CA always implies the verification of the host name, so `verify_ca` is the same as `verify_identity`. Through a DNS alias or a tunnel, only `required` without a CA works
- the library connects without encryption if the server does not support TLS, even with `required`. This gem closes such a connection and raises `ActiveRecord::IamAuth::InsecureConnectionError`, but by then the token has been sent

### Command line clients

`rails dbconsole`, and `db:schema:dump` / `db:schema:load` with `schema_format = :sql`, pass a token to `mysql` and `mysqldump`. The clients of both MySQL and MariaDB are supported.

As with passwords in Rails, the token is passed as `--password=` and can be seen by other users of the host in the process list.

### Without Rails

There is no Railtie. Tools that load Active Record on their own only need to require the gem:

```console
$ ridgepole --require activerecord-iam_auth --config config/database.yml --apply
```

## Limitations

- `reconnect: true` of mysql2 is rejected, because the client library would reconnect with the expired token. Active Record reconnects by itself
- RDS limits the rate of new connections with IAM authentication. See the [AWS documentation](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.IAMDBAuth.html) before using it with many short-lived processes

## Development

```console
$ bundle exec rspec # unit tests only

$ docker compose up -d # or podman compose
$ MYSQL_PORT=13306 MYSQL_NO_TLS_PORT=13307 bundle exec rspec
```

The tests of the authentication itself run against [AWS Emulator](https://github.com/aws/aws-emulator). Start it, set the environment variables it asks for, and run rspec:

```console
$ export AWS_ENDPOINT_URL=https://127.0.0.1:9297 AWS_REGION=us-east-1
$ export AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
$ export AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
$ bundle exec rspec
```

`RAILS_VERSION="~> 7.2.0" bundle update` switches the version of Active Record.

## License

[MIT](LICENSE.txt)
