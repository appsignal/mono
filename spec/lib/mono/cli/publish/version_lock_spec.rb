# frozen_string_literal: true

RSpec.describe Mono::Cli::Publish do
  include PublishHelper

  around { |example| with_mock_stdin { example.run } }

  context "with version_lock and a packages map" do
    it "releases every package together at one shared version" do
      prepare_ruby_project(
        "packages" => { "root_gem" => ".", "sub_gem" => "packages/sub_gem" },
        "version_lock" => true
      ) do
        create_ruby_package_files :name => "root_gem", :version => "1.2.3"
        create_changelog
        add_changeset :minor
        create_package :sub_gem do
          create_ruby_package_files :name => "sub_gem", :version => "1.2.3"
        end
      end
      confirm_publish_package
      output = run_publish(:lang => :ruby)

      project_dir = current_project_path
      sub_gem_dir = "#{project_dir}/packages/sub_gem"
      next_version = "1.3.0"
      tag = "v#{next_version}"

      expect(output).to has_publish_and_update_summary(
        :root_gem => {
          :old => "v1.2.3", :new => "v1.3.0", :bump => :minor
        },
        :sub_gem => {
          :old => "v1.2.3", :new => "v1.3.0", :bump => :minor
        }
      )

      in_project do
        # The root package reads and writes its files at the repository root.
        expect(read_ruby_gem_version_file).to have_ruby_version(next_version)
        changelog = read_changelog_file
        expect_changelog_to_include_version_header(changelog, next_version)
        expect_changelog_to_include_release_notes(changelog, :minor)

        # The package without changes of its own is released only to keep the
        # version in step, and its changelog says so.
        in_package :sub_gem do
          expect(read_ruby_gem_version_file).to have_ruby_version(next_version)
          changelog = read_changelog_file
          expect_changelog_to_include_version_header(changelog, next_version)
          expect(changelog).to include(
            "Released to keep the version in step with root_gem #{next_version}."
          )
        end

        expect(tag_changelog_contents(tag)).to eq(<<~CONTENTS.strip)
          ## Added

          - This is a minor changeset bump.
        CONTENTS
        expect(local_changes?).to be_falsy, local_changes.inspect
        expect(commited_files).to eql([
          ".changesets/1_minor.md",
          "CHANGELOG.md",
          "lib/example/version.rb",
          "packages/sub_gem/CHANGELOG.md",
          "packages/sub_gem/lib/example/version.rb"
        ])
      end

      expect(performed_commands).to eql([
        [project_dir, "git tag --list #{tag}"],
        [project_dir, "gem build"],
        [sub_gem_dir, "gem build"],
        [project_dir, "git add -A"],
        [
          project_dir,
          "git commit -m 'Publish version #{tag}' " \
            "-m 'Update version number and CHANGELOG.md.\n\n" \
            "- root_gem\n- sub_gem'"
        ],
        [project_dir, version_tag_command(tag, "tmp/v1-3-0_changesets.txt")],
        [project_dir, "gem push ./root_gem-#{next_version}.gem"],
        [project_dir, "gem push packages/sub_gem/sub_gem-#{next_version}.gem"],
        [project_dir, "git push origin main"],
        [project_dir, "git push origin #{tag}"]
      ])
      expect(exit_status).to eql(0), output
    end

    it "leaves dependency updates out of the tag annotation" do
      prepare_ruby_project(
        "packages" => { "root_gem" => ".", "sub_gem" => "packages/sub_gem" },
        "version_lock" => true
      ) do
        create_ruby_package_files :name => "root_gem", :version => "1.2.3"
        create_changelog
        add_changeset :patch
        create_package :sub_gem do
          create_ruby_package_files :name => "sub_gem",
            :version => "1.2.3",
            :dependencies => { "root_gem" => "1.2.3" }
          create_changelog
        end
      end
      confirm_publish_package
      output = run_publish(:lang => :ruby)

      next_version = "1.2.4"
      tag = "v#{next_version}"

      in_project do
        in_package :sub_gem do
          expect_changelog_to_include_package_bump(
            read_changelog_file, "root_gem", next_version
          )
        end

        expect(tag_changelog_contents(tag)).to eq(<<~CONTENTS.strip)
          ## Added

          - This is a patch changeset bump.
        CONTENTS
      end
      expect(exit_status).to eql(0), output
    end

    it "exits with an error when combined with a package selection" do
      prepare_ruby_project(
        "packages" => { "root_gem" => ".", "sub_gem" => "packages/sub_gem" },
        "version_lock" => true
      ) do
        create_ruby_package_files :name => "root_gem", :version => "1.2.3"
        create_changelog
        add_changeset :minor
        create_package :sub_gem do
          create_ruby_package_files :name => "sub_gem", :version => "1.2.3"
        end
      end
      output = run_publish(["--package", "root_gem"], :lang => :ruby)

      expect(output).to include(
        "The `version_lock` option releases every package in the repository " \
          "together, so a `--package` selection cannot be used with it."
      )
      expect(performed_commands).to be_empty
      expect(exit_status).to eql(1), output
    end
  end

  context "with version_lock and Elixir packages that depend on each other" do
    def create_root_package_mix
      File.write("mix.exs", <<~MIX)
        defmodule Root.MixProject do
          use Mix.Project

          @version "1.2.3"

          def project do
            [app: :root, version: @version, deps: deps()]
          end

          defp deps do
            [{:jason, "~> 1.0"}]
          end
        end
      MIX
    end

    def create_companion_package_mix
      File.write("mix.exs", <<~MIX)
        defmodule Companion.MixProject do
          use Mix.Project

          @version "1.2.3"

          def project do
            [app: :companion, version: @version, deps: deps()]
          end

          defp deps do
            [
              {:root, "== " <> @version, path: "../..", hex: :root},
              {:jason, "~> 1.0"}
            ]
          end
        end
      MIX
    end

    def prepare_companion_project
      prepare_elixir_project(
        "packages" => { "companion" => "packages/companion", "root" => "." },
        "version_lock" => true
      ) do
        create_root_package_mix
        create_changelog
        yield if block_given?
        create_package :companion do
          create_companion_package_mix
          yield :companion if block_given?
        end
      end
    end

    it "publishes the package depended on first when it has the changes" do
      prepare_companion_project do |package|
        add_changeset :patch unless package
      end
      confirm_publish_package
      output = run_publish(:lang => :elixir)

      project_dir = current_project_path
      companion_dir = "#{project_dir}/packages/companion"
      next_version = "1.2.4"

      in_project do
        expect(File.read("mix.exs")).to include(%(@version "#{next_version}"))
        in_package :companion do
          expect(File.read("mix.exs")).to include(%(@version "#{next_version}"))
          expect_changelog_to_include_package_bump(
            read_changelog_file, "root", next_version
          )
        end
      end

      publish_commands = performed_commands.select do |_dir, command|
        command.start_with?("mix hex.publish")
      end
      expect(publish_commands).to eql([
        [project_dir, "mix hex.publish package --yes"],
        [companion_dir, "mix hex.publish package --yes"]
      ])
      expect(exit_status).to eql(0), output
    end

    it "publishes the package depended on first when only its dependent has changes" do
      prepare_companion_project do |package|
        add_changeset :patch if package
      end
      confirm_publish_package
      output = run_publish(:lang => :elixir)

      project_dir = current_project_path
      companion_dir = "#{project_dir}/packages/companion"
      next_version = "1.2.4"

      in_project do
        expect(File.read("mix.exs")).to include(%(@version "#{next_version}"))
        expect(read_changelog_file).to include(
          "Released to keep the version in step with companion #{next_version}."
        )
      end

      build_commands = performed_commands.select do |_dir, command|
        command == "mix compile"
      end
      expect(build_commands).to eql([
        [project_dir, "mix compile"],
        [companion_dir, "mix compile"]
      ])
      publish_commands = performed_commands.select do |_dir, command|
        command.start_with?("mix hex.publish")
      end
      expect(publish_commands).to eql([
        [project_dir, "mix hex.publish package --yes"],
        [companion_dir, "mix hex.publish package --yes"]
      ])
      expect(exit_status).to eql(0), output
    end
  end
end
