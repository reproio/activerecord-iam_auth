# frozen_string_literal: true

require_relative "lib/active_record/iam_auth/version"

Gem::Specification.new do |spec|
  spec.name = "activerecord-iam_auth"
  spec.version = ActiveRecord::IamAuth::VERSION
  spec.authors = ["joker1007"]

  spec.summary = "Amazon RDS IAM database authentication for Active Record"
  spec.description = "Generates an Amazon RDS IAM authentication token for every new connection of the mysql2 and trilogy adapters."
  spec.homepage = "https://github.com/reproio/activerecord-iam_auth"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*.rb", "README.md", "CHANGELOG.md", "LICENSE.txt"]
  spec.require_paths = ["lib"]

  spec.add_dependency "activerecord", ">= 7.2", "< 8.2"
  spec.add_dependency "aws-sdk-core", "~> 3"
  spec.add_dependency "aws-sigv4", "~> 1"
end
