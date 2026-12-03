---
bump: patch
type: fix
---

Find the dependencies of an Elixir package on the other packages in the repository when the dependency has options, such as `{:appsignal, "== " <> @version, path: "../.."}`, or is split over several lines. mono releases a package after the packages it depends on, and records in its changelog which of them it was released with.
