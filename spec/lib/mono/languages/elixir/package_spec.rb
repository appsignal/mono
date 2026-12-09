# frozen_string_literal: true

RSpec.describe Mono::Languages::Elixir::Package do
  let(:config) { mono_config }

  describe "#current_version" do
    context "with a version set in the project block" do
      it "extracts the current version" do
        package_name = "test_package"
        create_package_with_dependencies package_name, {}

        package = package_for_path(package_name)
        expect(package.current_version).to eql(Mono::Version::Semver.new(1, 2, 3))
      end
    end

    context "with a version set in a module attribute" do
      it "extracts the current version" do
        package_name = "test_package"
        create_package_with_dependencies package_name, {}, true

        package = package_for_path(package_name)
        expect(package.current_version).to eql(Mono::Version::Semver.new(1, 2, 3))
      end
    end
  end

  describe "#dependencies" do
    context "without dependencies" do
      it "returns empty hash" do
        package_name = "test_package"
        create_package_with_dependencies package_name, {}

        package = package_for_path(package_name)
        expect(package.dependencies).to eql({})
      end
    end

    context "with dependencies" do
      it "returns dependencies hash" do
        package_name = "test_package"
        create_package_with_dependencies package_name,
          "lodash" => "4.17.21",
          "tslib" => "2.2.0",
          "moment" => "2.29.1"

        package = package_for_path(package_name)
        expect(package.dependencies).to eql(
          "lodash" => "4.17.21",
          "tslib" => "2.2.0",
          "moment" => "2.29.1"
        )
      end
    end
  end

  describe "#dependencies with dependency options" do
    it "returns dependencies with options and built requirements" do
      package_name = "test_package"
      prepare_new_project do
        create_package package_name do
          File.write("mix.exs", <<~MIX)
            defmodule TestPackage.MixProject do
              use Mix.Project

              @version "1.2.3"

              def project do
                [app: :test_package, version: @version, deps: deps()]
              end

              defp deps do
                [
                  {:appsignal, "== " <> @version, path: "../..", hex: :appsignal},
                  {:opentelemetry, "~> 1.5"},
                  {:ex_doc, "~> 0.12", only: :dev, runtime: false},
                  {:jason,
                   "~> 1.0"},
                  {:finch, finch_version}
                ]
              end
            end
          MIX
        end
      end

      package = package_for_path(package_name)
      expect(package.dependencies).to eql(
        "appsignal" => %("== " <> @version),
        "opentelemetry" => "~> 1.5",
        "ex_doc" => "~> 0.12",
        "jason" => "~> 1.0",
        "finch" => "finch_version"
      )
    end
  end

  def create_package_with_dependencies(path, dependencies, version_in_module_attribute = false) # rubocop:disable Style/OptionalBooleanParameter
    prepare_new_project do
      create_package path do
        create_package_mix :version => "1.2.3",
          :dependencies => dependencies,
          :version_in_module_attribute? => version_in_module_attribute
      end
    end
  end

  def package_for_path(path)
    described_class.new(nil, package_path(path), config)
  end
end
