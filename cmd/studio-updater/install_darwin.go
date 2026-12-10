package main

import (
	"bytes"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"

	"golang.org/x/sys/unix"
)

const packageSuffix = "-macos-arm64.dmg"

func versionFile(target string) string {
	return filepath.Join(target, "Contents", "Resources", "studio-release.txt")
}

func install(next plan, archive string) error {
	mount, err := os.MkdirTemp("", "studio-dmg-")
	if err != nil {
		return err
	}
	defer os.Remove(mount)
	if err := run(exec.Command("/usr/bin/hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", mount, archive)); err != nil {
		return err
	}
	defer run(exec.Command("/usr/bin/hdiutil", "detach", mount))

	source := filepath.Join(mount, "Game Dubbing Studio.app")
	stage, err := os.MkdirTemp(filepath.Dir(next.Target), ".studio-update-")
	if err != nil {
		return fmt.Errorf("нет доступа к директории приложения: %w", err)
	}
	defer os.RemoveAll(stage)
	replacement := filepath.Join(stage, filepath.Base(next.Target))
	if err := run(exec.Command("/usr/bin/ditto", source, replacement)); err != nil {
		return err
	}
	if err := verifyBundle(replacement, next.Version); err != nil {
		return err
	}
	return unix.RenameatxNp(unix.AT_FDCWD, replacement, unix.AT_FDCWD, next.Target, unix.RENAME_SWAP)
}

func verifyBundle(app, version string) error {
	if err := run(exec.Command("/usr/bin/codesign", "--verify", "--deep", "--strict", app)); err != nil {
		return err
	}
	info := filepath.Join(app, "Contents", "Info.plist")
	readKey := func(key string) string {
		value, _ := exec.Command("/usr/libexec/PlistBuddy", "-c", "Print "+key, info).Output()
		return string(bytes.TrimSpace(value))
	}
	if readKey("CFBundleIdentifier") != "io.github.hecatoncheir.gameDubbingStudio" ||
		readKey("CFBundleShortVersionString") != version[1:] {
		return errors.New("идентификатор или версия приложения в образе не совпали")
	}
	return nil
}
