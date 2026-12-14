package main

import (
	"context"
	"fmt"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/osinfra-io/${{values.component_id}}/internal/config"
	"github.com/osinfra-io/${{values.component_id}}/internal/observability"
)

func main() {
	ctx := context.Background()

	conf := config.Load()
	if err := conf.Validate(); err != nil {
		fmt.Fprintf(os.Stderr, "Configuration validation failed: %v\n", err)
		os.Exit(1)
	}

	logger := observability.Init(conf.LogLevel)
	logger.InfoContext(ctx, "application is starting")

	mux := http.NewServeMux()
	mux.HandleFunc("/healthz", healthzHandler)
	mux.HandleFunc("/", notFoundHandler)

	handler := observability.RequestLoggingMiddleware(mux)

	server := &http.Server{
		Addr:         ":" + conf.Server.Port,
		ReadTimeout:  conf.Server.ReadTimeout,
		WriteTimeout: conf.Server.WriteTimeout,
		IdleTimeout:  conf.Server.IdleTimeout,
		Handler:      handler,
	}

	serverErr := make(chan error, 1)
	go func() {
		logger.InfoContext(ctx, "starting server", "port", conf.Server.Port)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			serverErr <- err
			return
		}
		serverErr <- nil
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)

	select {
	case err := <-serverErr:
		logger.ErrorContext(ctx, "server failed to start", "error", err)
		os.Exit(1)
	case <-quit:
	}
	logger.InfoContext(ctx, "shutting down server")

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := server.Shutdown(shutdownCtx); err != nil {
		logger.ErrorContext(ctx, "server forced to shutdown", "error", err)
	}

	logger.InfoContext(ctx, "server exiting")
}

func healthzHandler(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte(`{"status":"ok"}`))
}

func notFoundHandler(w http.ResponseWriter, _ *http.Request) {
	http.Error(w, "not found", http.StatusNotFound)
}
