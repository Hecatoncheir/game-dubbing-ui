package main

import (
	"os/exec"
	"path/filepath"
)

const packageSuffix = "-linux-x86_64.run"

func versionFile(target string) string {
	return filepath.Join(target, "studio-release.txt")
}

func install(_ plan, archive string) error {
	return run(exec.Command("/bin/bash", archive))
}
