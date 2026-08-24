package main

import (
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestHealthSemantics(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name       string
		path       string
		app        *application
		wantStatus int
	}{
		{
			name:       "liveness ignores readiness failure",
			path:       "/livez",
			app:        testApplication(true, false, 0),
			wantStatus: http.StatusOK,
		},
		{
			name:       "startup reports startup delay",
			path:       "/startupz",
			app:        testApplication(false, false, time.Minute),
			wantStatus: http.StatusServiceUnavailable,
		},
		{
			name:       "readiness reports forced failure",
			path:       "/readyz",
			app:        testApplication(true, false, 0),
			wantStatus: http.StatusServiceUnavailable,
		},
		{
			name:       "readiness reports draining",
			path:       "/readyz",
			app:        testApplication(false, true, 0),
			wantStatus: http.StatusServiceUnavailable,
		},
		{
			name:       "readiness succeeds after startup",
			path:       "/readyz",
			app:        testApplication(false, false, 0),
			wantStatus: http.StatusOK,
		},
	}

	for _, test := range tests {
		test := test
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()
			request := httptest.NewRequest(http.MethodGet, test.path, nil)
			response := httptest.NewRecorder()
			test.app.routes(slog.New(slog.NewTextHandler(io.Discard, nil))).ServeHTTP(response, request)
			if response.Code != test.wantStatus {
				t.Fatalf("status = %d, want %d; body=%s", response.Code, test.wantStatus, response.Body.String())
			}
		})
	}
}

func TestDurationFromSeconds(t *testing.T) {
	t.Setenv("TEST_SECONDS", "61")
	if _, err := durationFromSeconds("TEST_SECONDS", 0); err == nil {
		t.Fatal("expected an error for a delay above the safety ceiling")
	}
}

func testApplication(forceNotReady, draining bool, startupDelay time.Duration) *application {
	app := &application{
		startedAt:     time.Now(),
		startupDelay:  startupDelay,
		forceNotReady: forceNotReady,
		hostname:      "test-host",
	}
	app.draining.Store(draining)
	return app
}
