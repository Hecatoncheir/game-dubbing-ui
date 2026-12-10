package main

import (
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

func (b *bridge) singleWAV(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, 128<<20)
	if err := r.ParseMultipartForm(1 << 20); err != nil {
		requestError(w, "Выберите WAV общим объёмом до 128 МиБ", http.StatusBadRequest)
		return
	}
	defer r.MultipartForm.RemoveAll()
	text := strings.TrimSpace(r.FormValue("text"))
	if text == "" {
		requestError(w, "Введите текст озвучки", http.StatusBadRequest)
		return
	}
	dir, err := os.MkdirTemp("", "game-dubbing-ui-")
	if err != nil {
		requestError(w, err.Error(), http.StatusInternalServerError)
		return
	}
	defer os.RemoveAll(dir)
	reference := filepath.Join(dir, "original.wav")
	output := filepath.Join(dir, "dub.wav")
	if err := copyUpload(r, "original", reference); err != nil {
		requestError(w, err.Error(), http.StatusBadRequest)
		return
	}
	var args []string
	for _, key := range []string{"tts", "device"} {
		if value := r.FormValue(key); value != "" {
			args = append(args, "--"+key+"="+value)
		}
	}
	args = append(args, reference, output, "--text="+text, "--english="+r.FormValue("english"))
	if len(r.MultipartForm.File["previous"]) > 0 {
		previous := filepath.Join(dir, "previous.wav")
		if err := copyUpload(r, "previous", previous); err != nil {
			requestError(w, err.Error(), http.StatusBadRequest)
			return
		}
		args = append(args, "--previous="+previous)
	}
	switch r.FormValue("intonation") {
	case "no-intonation", "transfer-pitch", "whisper":
		args = append(args, "--"+r.FormValue("intonation"))
	}

	cmd := exec.CommandContext(r.Context(), b.executable, args...)
	cmd.Cancel = func() error { return cmd.Process.Signal(os.Interrupt) }
	cmd.WaitDelay = 8 * time.Second
	outputText, err := cmd.CombinedOutput()
	if err != nil {
		tail := outputText[max(0, len(outputText)-8192):]
		requestError(w, fmt.Sprintf("Синтез WAV завершился с ошибкой: %v\n%s", err, tail), http.StatusUnprocessableEntity)
		return
	}
	w.Header().Set("Content-Type", "audio/wav")
	w.Header().Set("Cache-Control", "no-store")
	http.ServeFile(w, r, output)
}

func copyUpload(r *http.Request, name, path string) error {
	file, _, err := r.FormFile(name)
	if err != nil {
		return fmt.Errorf("выберите файл WAV для поля %s", name)
	}
	defer file.Close()
	return writeUpload(file, path)
}

func writeUpload(file multipart.File, path string) error {
	dest, err := os.Create(path)
	if err != nil {
		return err
	}
	_, err = io.Copy(dest, file)
	closeErr := dest.Close()
	if err != nil {
		return err
	}
	return closeErr
}
