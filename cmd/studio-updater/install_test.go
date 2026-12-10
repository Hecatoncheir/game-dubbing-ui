package main

import (
	"crypto/sha256"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestVerifyInstaller(t *testing.T) {
	body := []byte("содержимое установщика")
	archive := filepath.Join(t.TempDir(), "installer")
	if err := os.WriteFile(archive, body, 0600); err != nil {
		t.Fatal(err)
	}
	size := int64(len(body))
	digest := fmt.Sprintf("%x", sha256.Sum256(body))
	if err := verify(archive, digest, size); err != nil {
		t.Fatal(err)
	}
	if err := verify(archive, digest, size-1); err == nil {
		t.Fatal("установщик неправильного размера прошёл проверку")
	}
	if err := verify(archive, strings.Repeat("0", 64), size); err == nil {
		t.Fatal("установщик с неверной SHA-256 прошёл проверку")
	}
}

func TestUpdateInstalledBundle(t *testing.T) {
	archive := os.Getenv("STUDIO_TEST_ASSET")
	if archive == "" {
		t.Skip("STUDIO_TEST_ASSET указывается при проверке установщика")
	}
	target := os.Getenv("STUDIO_TEST_TARGET")
	version := "v" + os.Getenv("STUDIO_VERSION")
	if !filepath.IsAbs(archive) || !filepath.IsAbs(target) || !versionPattern.MatchString(version) {
		t.Fatal("не указаны абсолютные пути установщика, тестовой сборки или версия")
	}

	marker := versionFile(target)
	previous := "v0.0.0"
	if err := os.WriteFile(marker, []byte(previous), 0600); err != nil {
		t.Fatal(err)
	}
	if err := install(plan{Current: previous, Version: version, Target: target}, archive); err != nil {
		t.Fatal(err)
	}
	installed, err := os.ReadFile(marker)
	if err != nil || strings.TrimSpace(string(installed)) != version {
		t.Fatalf("после обновления ожидается %s, получено %q (%v)", version, installed, err)
	}
}
