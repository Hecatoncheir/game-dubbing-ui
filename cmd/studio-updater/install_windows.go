package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"

	"golang.org/x/sys/windows"
)

const packageSuffix = "-windows-x64.exe"

func versionFile(target string) string {
	return filepath.Join(target, "studio-release.txt")
}

func waitForExit(pid int) error {
	process, err := windows.OpenProcess(windows.SYNCHRONIZE, false, uint32(pid))
	if errors.Is(err, windows.ERROR_INVALID_PARAMETER) {
		return nil
	}
	if err != nil {
		return err
	}
	defer windows.CloseHandle(process)
	state, err := windows.WaitForSingleObject(process, windows.INFINITE)
	if err != nil {
		return err
	}
	if state != windows.WAIT_OBJECT_0 {
		return fmt.Errorf("ожидание завершения приложения: %d", state)
	}
	return nil
}

func lockFile(file *os.File) error {
	var offset windows.Overlapped
	return windows.LockFileEx(
		windows.Handle(file.Fd()),
		windows.LOCKFILE_EXCLUSIVE_LOCK|windows.LOCKFILE_FAIL_IMMEDIATELY,
		0, 1, 0, &offset,
	)
}

func install(next plan, archive string) error {
	command := exec.Command(archive)
	command.SysProcAttr = &syscall.SysProcAttr{
		CmdLine: windows.EscapeArg(archive) +
			` /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOCLOSEAPPLICATIONS /DIR="` +
			next.Target + `"`,
	}
	return run(command)
}
