package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"sync/atomic"
	"syscall"
	"time"
)

type application struct {
	startedAt     time.Time
	startupDelay  time.Duration
	shutdownDelay time.Duration
	forceNotReady bool
	draining      atomic.Bool
	hostname      string
}

type healthResponse struct {
	Status   string `json:"status"`
	Hostname string `json:"hostname"`
}

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	app, err := newApplicationFromEnvironment()
	if err != nil {
		logger.Error("invalid configuration", "error", err)
		os.Exit(2)
	}

	server := &http.Server{
		Addr:              envOrDefault("LISTEN_ADDRESS", ":8080"),
		Handler:           app.routes(logger),
		ReadHeaderTimeout: 3 * time.Second,
		ReadTimeout:       5 * time.Second,
		WriteTimeout:      5 * time.Second,
		IdleTimeout:       30 * time.Second,
	}

	serverErrors := make(chan error, 1)
	go func() {
		logger.Info("server starting", "address", server.Addr, "hostname", app.hostname)
		serverErrors <- server.ListenAndServe()
	}()

	shutdownSignals := make(chan os.Signal, 1)
	signal.Notify(shutdownSignals, syscall.SIGINT, syscall.SIGTERM)

	select {
	case received := <-shutdownSignals:
		logger.Info("shutdown signal received", "signal", received.String())
	case serveErr := <-serverErrors:
		if !errors.Is(serveErr, http.ErrServerClosed) {
			logger.Error("server stopped unexpectedly", "error", serveErr)
			os.Exit(1)
		}
		return
	}

	app.draining.Store(true)
	if app.shutdownDelay > 0 {
		logger.Info("draining before shutdown", "delay", app.shutdownDelay.String())
		time.Sleep(app.shutdownDelay)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := server.Shutdown(ctx); err != nil {
		logger.Error("graceful shutdown failed", "error", err)
		os.Exit(1)
	}
	logger.Info("server stopped")
}

func newApplicationFromEnvironment() (*application, error) {
	startupDelay, err := durationFromSeconds("STARTUP_DELAY_SECONDS", 0)
	if err != nil {
		return nil, err
	}
	shutdownDelay, err := durationFromSeconds("SHUTDOWN_DELAY_SECONDS", 3)
	if err != nil {
		return nil, err
	}
	forceNotReady, err := strconv.ParseBool(envOrDefault("FORCE_NOT_READY", "false"))
	if err != nil {
		return nil, fmt.Errorf("FORCE_NOT_READY: %w", err)
	}
	hostname, err := os.Hostname()
	if err != nil {
		hostname = "unknown"
	}
	return &application{
		startedAt:     time.Now(),
		startupDelay:  startupDelay,
		shutdownDelay: shutdownDelay,
		forceNotReady: forceNotReady,
		hostname:      hostname,
	}, nil
}

func (app *application) routes(logger *slog.Logger) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /", app.handleRoot)
	mux.HandleFunc("GET /livez", app.handleLiveness)
	mux.HandleFunc("GET /startupz", app.handleStartup)
	mux.HandleFunc("GET /readyz", app.handleReadiness)
	return loggingMiddleware(logger, mux)
}

func (app *application) handleRoot(writer http.ResponseWriter, _ *http.Request) {
	writeJSON(writer, http.StatusOK, healthResponse{Status: "ok", Hostname: app.hostname})
}

func (app *application) handleLiveness(writer http.ResponseWriter, _ *http.Request) {
	writeJSON(writer, http.StatusOK, healthResponse{Status: "alive", Hostname: app.hostname})
}

func (app *application) handleStartup(writer http.ResponseWriter, _ *http.Request) {
	if time.Since(app.startedAt) < app.startupDelay {
		writeJSON(writer, http.StatusServiceUnavailable, healthResponse{Status: "starting", Hostname: app.hostname})
		return
	}
	writeJSON(writer, http.StatusOK, healthResponse{Status: "started", Hostname: app.hostname})
}

func (app *application) handleReadiness(writer http.ResponseWriter, _ *http.Request) {
	if app.draining.Load() {
		writeJSON(writer, http.StatusServiceUnavailable, healthResponse{Status: "draining", Hostname: app.hostname})
		return
	}
	if time.Since(app.startedAt) < app.startupDelay {
		writeJSON(writer, http.StatusServiceUnavailable, healthResponse{Status: "starting", Hostname: app.hostname})
		return
	}
	if app.forceNotReady {
		writeJSON(writer, http.StatusServiceUnavailable, healthResponse{Status: "not_ready", Hostname: app.hostname})
		return
	}
	writeJSON(writer, http.StatusOK, healthResponse{Status: "ready", Hostname: app.hostname})
}

func loggingMiddleware(logger *slog.Logger, next http.Handler) http.Handler {
	return http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		started := time.Now()
		next.ServeHTTP(writer, request)
		logger.Info("request", "method", request.Method, "path", request.URL.Path, "duration_ms", time.Since(started).Milliseconds())
	})
}

func writeJSON(writer http.ResponseWriter, status int, value any) {
	writer.Header().Set("Content-Type", "application/json")
	writer.WriteHeader(status)
	_ = json.NewEncoder(writer).Encode(value)
}

func durationFromSeconds(name string, fallback int) (time.Duration, error) {
	raw := envOrDefault(name, strconv.Itoa(fallback))
	seconds, err := strconv.Atoi(raw)
	if err != nil || seconds < 0 || seconds > 60 {
		return 0, fmt.Errorf("%s must be an integer between 0 and 60", name)
	}
	return time.Duration(seconds) * time.Second, nil
}

func envOrDefault(name, fallback string) string {
	if value, ok := os.LookupEnv(name); ok {
		return value
	}
	return fallback
}
