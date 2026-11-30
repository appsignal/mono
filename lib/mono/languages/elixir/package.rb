# frozen_string_literal: true

module Mono
  module Languages
    module Elixir
      class Package < PackageBase
        def current_version
          @current_version ||=
            begin
              contents = read_mix_exs
              matches = VERSION_REGEX.match(contents)
              Version::Semver.parse(matches[2])
            end
        end

        def dependencies
          return @dependencies if defined? @dependencies

          @dependencies = {}
          read_mix_exs.scan(DEPENDENCY_REGEX) do |name, requirement|
            @dependencies[name] = requirement(requirement)
          end
          @dependencies
        end

        def update_spec
          contents = read_mix_exs
          new_contents =
            contents.sub(VERSION_REGEX, "\\1 \"#{next_version}\"\\3")
          File.write(mix_exs_path, new_contents)
        end

        def bootstrap_package(_options = {})
          run_command_in_package "mix deps.get"
        end

        def publish_package
          run_command_in_package "mix hex.publish --yes", :retry => true
        end

        def build_package
          run_command_in_package "mix compile"
        end

        def test_package
          run_command_in_package "mix test"
        end

        def clean_package
          run_command_in_package "rm -rf _build"
        end

        def unbootstrap_package
          run_command_in_package "mix deps.clean --all && mix clean"
        end

        private

        VERSION_REGEX = /(@version|version:) "(.*)"(,?)$/
        DEPENDENCY_REGEX = /^\s*{:(\w+),\s*("[^"]*"|[^,}]+?)\s*[,}]/

        def requirement(source)
          literal = /\A"([^"]*)"\z/.match(source)
          literal ? literal[1] : source
        end

        def read_mix_exs
          File.read(mix_exs_path)
        end

        def mix_exs_path
          package_path("mix.exs")
        end
      end
    end
  end
end
