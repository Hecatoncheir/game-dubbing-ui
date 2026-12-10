package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
)

type plan struct {
	PID     int    `json:"pid"`
	Current string `json:"current"`
	Version string `json:"version"`
	Target  string `json:"target"`
	Archive string `json:"archive"`
	SHA256  string `json:"sha256"`
	Size    int64  `json:"size"`
}

var versionPattern = regexp.MustCompile(`^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$`)

func main() {
	if len(os.Args) != 2 {
		return
	}
	name := os.Args[1]
	data, err := os.ReadFile(name)
	if err != nil {
		return
	}
	var next plan
	if err := json.Unmarshal(data, &next); err != nil || !next.valid() {
		return
	}

	stage := filepath.Dir(name)
	root := filepath.Dir(stage)
	defer func() {
		_ = os.Remove(filepath.Join(stage, next.Archive))
		_ = os.Remove(name)
		_ = os.WriteFile(filepath.Join(stage, "finished"), nil, 0600)
	}()

	if err := waitForExit(next.PID); err != nil {
		_ = writeResult(root, next, err)
		return
	}
	lock, err := os.OpenFile(filepath.Join(root, "install.lock"), os.O_CREATE|os.O_RDWR, 0600)
	if err != nil {
		_ = writeResult(root, next, err)
		return
	}
	defer lock.Close()
	if err := lockFile(lock); err != nil {
		return
	}

	installed, err := os.ReadFile(versionFile(next.Target))
	if err != nil || strings.TrimSpace(string(installed)) != next.Current {
		return
	}
	archive := filepath.Join(stage, next.Archive)
	err = verify(archive, next.SHA256, next.Size)
	if err == nil {
		err = install(next, archive)
	}
	_ = writeResult(root, next, err)
}

func (next plan) valid() bool {
	digest, err := hex.DecodeString(next.SHA256)
	return next.PID > 1 && filepath.IsAbs(next.Target) &&
		versionPattern.MatchString(next.Current) && versionPattern.MatchString(next.Version) &&
		next.Archive == "Game-Dubbing-Studio-"+next.Version+packageSuffix &&
		next.Size > 0 && next.Size <= 200<<20 && err == nil && len(digest) == sha256.Size
}

func verify(archive, digest string, size int64) error {
	file, err := os.Open(archive)
	if err != nil {
		return err
	}
	defer file.Close()
	hash := sha256.New()
	count, err := io.Copy(hash, io.LimitReader(file, size+1))
	if err != nil {
		return err
	}
	if count != size || hex.EncodeToString(hash.Sum(nil)) != digest {
		return errors.New("размер или SHA-256 установщика не совпали")
	}
	return nil
}

func writeResult(root string, next plan, failure error) error {
	message := ""
	if failure != nil {
		message = fmt.Sprintf("Не удалось установить студию %s: %v", next.Version, failure)
	}
	data, err := json.Marshal(struct {
		Current string `json:"current"`
		Error   string `json:"error"`
	}{next.Current, message})
	if err != nil {
		return err
	}
	file, err := os.CreateTemp(root, ".result-")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	_, writeErr := file.Write(data)
	if err := errors.Join(writeErr, file.Close()); err != nil {
		return err
	}
	return os.Rename(file.Name(), filepath.Join(root, "result.json"))
}

func run(command *exec.Cmd) error {
	output, err := command.CombinedOutput()
	if err != nil {
		message := strings.TrimSpace(string(output))
		if message != "" {
			return fmt.Errorf("%s: %w (%s)", filepath.Base(command.Path), err, message)
		}
		return fmt.Errorf("%s: %w", filepath.Base(command.Path), err)
	}
	return nil
}
