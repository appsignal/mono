---
bump: patch
type: fix
---

Release the packages of a version-locked repository in dependency order when the package that is depended on has no changes of its own. mono released a package before a package it depends on in that case, so the package manager could receive a package that requires a version of its dependency that was not published yet.
