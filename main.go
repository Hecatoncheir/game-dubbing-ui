package main

import (
	"bytes"
	"context"
	"embed"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

//go:embed web
var assets embed.FS

func main() {
	log.SetFlags(0)
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	cli := flag.String("cli", "game-dubbing", "Путь к исполняемому файлу game-dubbing")
	games := flag.String("games", "Games", "Директория профилей игр")
	port := flag.Uint("port", 4173, "Локальный порт (0 для свободного порта)")
	flag.Parse()

	executable, err := exec.LookPath(*cli)
	if err != nil {
		return fmt.Errorf("найдите или соберите game-dubbing и передайте путь через --cli: %w", err)
	}
	executable, err = filepath.Abs(executable)
	if err != nil {
		return err
	}
	root, err := filepath.Abs(*games)
	if err != nil {
		return err
	}
	// Слушаем только loopback. У MCP есть операции записи и удаления.
	listener, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", *port))
	if err != nil {
		return err
	}
	defer listener.Close()

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	cmd := exec.CommandContext(ctx, executable, "mcp", "--games", root)
	cmd.Dir = filepath.Dir(executable)
	cmd.Stderr = os.Stderr
	client := mcp.NewClient(&mcp.Implementation{Name: "game-dubbing-ui", Version: "0.1.0"}, nil)
	connectCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	session, err := client.Connect(connectCtx, &mcp.CommandTransport{Command: cmd, MaxLineLength: 20 << 20}, nil)
	cancel()
	if err != nil {
		return fmt.Errorf("подключение к game-dubbing: %w", err)
	}
	defer session.Close()

	rpc := &bridge{session: session, games: root, executable: executable}
	server := &http.Server{Handler: rpc.handler(listener.Addr().String()), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: time.Minute}
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		if server.Shutdown(shutdown) != nil {
			server.Close()
		}
	}()
	log.Printf("Студия озвучки · http://%s", listener.Addr())
	err = server.Serve(listener)
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}

type bridge struct {
	session    *mcp.ClientSession
	games      string
	executable string
}

func (b *bridge) handler(host string) http.Handler {
	web, err := fs.Sub(assets, "web")
	if err != nil {
		panic(err)
	}
	mux := http.NewServeMux()
	mux.Handle("GET /", http.FileServer(http.FS(web)))
	mux.HandleFunc("POST /api/tool/{name}", b.tool)
	mux.HandleFunc("GET /api/audio", b.audio)
	mux.HandleFunc("POST /api/wav", b.singleWAV)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != host || (r.Header.Get("Origin") != "" && r.Header.Get("Origin") != "http://"+host) {
			http.Error(w, "Доступен только локальный интерфейс", http.StatusForbidden)
			return
		}
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Cross-Origin-Resource-Policy", "same-origin")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; media-src 'self' blob:; frame-ancestors 'none'; form-action 'self'; base-uri 'none'")
		mux.ServeHTTP(w, r)
	})
}

var allowedTools = map[string]bool{
	"list_games": true, "get_profile_status": true, "search_lines": true, "get_line": true,
	"list_review": true, "compare_takes": true, "select_take": true,
	"list_dub_folders": true, "estimate_redub_folders": true,
	"start_job": true, "list_jobs": true, "get_job": true, "stop_job": true,
	"list_engines": true, "get_environment": true, "install_environment": true, "remove_engine": true,
	"list_preparations": true, "prepare_game": true,
	"list_steam_games": true, "inspect_steam_game": true, "prepare_steam_episode": true,
}

func (b *bridge) call(ctx context.Context, name string, args any) (*mcp.CallToolResult, error) {
	out, err := b.session.CallTool(ctx, &mcp.CallToolParams{Name: name, Arguments: args})
	if err != nil {
		return nil, err
	}
	if err = out.GetError(); err != nil {
		return nil, err
	}
	return out, nil
}

func (b *bridge) tool(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue("name")
	if !allowedTools[name] {
		requestError(w, "Неизвестная операция", http.StatusNotFound)
		return
	}
	if mime := r.Header.Get("Content-Type"); mime != "application/json" {
		requestError(w, "Ожидается JSON", http.StatusUnsupportedMediaType)
		return
	}
	var args map[string]json.RawMessage
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20))
	if err := dec.Decode(&args); err != nil || args == nil || dec.Decode(new(any)) != io.EOF {
		requestError(w, "Ожидается объект JSON", http.StatusBadRequest)
		return
	}
	out, err := b.call(r.Context(), name, args)
	if err != nil {
		requestError(w, err.Error(), http.StatusUnprocessableEntity)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, out.StructuredContent)
}

func (b *bridge) audio(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	game, id, take := q.Get("game"), q.Get("id"), q.Get("take")
	if !filepath.IsLocal(game) || filepath.Base(game) != game {
		requestError(w, "Укажите профиль игры", http.StatusBadRequest)
		return
	}
	out, err := b.call(r.Context(), "get_audio", map[string]string{"game": game, "id": id, "take": take})
	if err != nil {
		requestError(w, err.Error(), http.StatusNotFound)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", "audio/wav")
	for _, c := range out.Content {
		if audio, ok := c.(*mcp.AudioContent); ok {
			http.ServeContent(w, r, "clip.wav", time.Time{}, bytes.NewReader(audio.Data))
			return
		}
	}
	for _, c := range out.Content {
		if path, ok := c.(*mcp.TextContent); ok {
			if file, err := b.openAudio(game, path.Text); err == nil {
				defer file.Close()
				http.ServeContent(w, r, "clip.wav", time.Time{}, file)
				return
			}
		}
	}
	requestError(w, "Не удалось открыть WAV", http.StatusNotFound)
}

func (b *bridge) openAudio(game, path string) (*os.File, error) {
	rootPath := filepath.Join(b.games, game)
	rel, err := filepath.Rel(rootPath, path)
	if err != nil || !filepath.IsLocal(rel) || !strings.EqualFold(filepath.Ext(rel), ".wav") {
		return nil, errors.New("путь WAV находится вне профиля")
	}
	root, err := os.OpenRoot(rootPath)
	if err != nil {
		return nil, err
	}
	defer root.Close()
	file, err := root.Open(rel)
	if err != nil {
		return nil, err
	}
	if info, err := file.Stat(); err != nil || !info.Mode().IsRegular() {
		file.Close()
		return nil, errors.New("ожидался обычный файл WAV")
	}
	return file, nil
}

func requestError(w http.ResponseWriter, message string, code int) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(map[string]string{"error": message})
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	json.NewEncoder(w).Encode(v)
}
