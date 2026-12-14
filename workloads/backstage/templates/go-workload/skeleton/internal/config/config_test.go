package config

import (
	"testing"
	"time"
)

func TestLoadDefaults(t *testing.T) {
	c := Load()

	if c.Server.Port != "8080" {
		t.Errorf("expected default port 8080, got %s", c.Server.Port)
	}
	if c.LogLevel != "info" {
		t.Errorf("expected default log level info, got %s", c.LogLevel)
	}
	if err := c.Validate(); err != nil {
		t.Errorf("expected default config to be valid, got error: %v", err)
	}
}

func TestValidateInvalidPort(t *testing.T) {
	c := Load()
	c.Server.Port = "not-a-port"

	if err := c.Validate(); err == nil {
		t.Error("expected error for invalid port, got nil")
	}
}

func TestValidateNonPositiveTimeout(t *testing.T) {
	c := Load()
	c.Server.ReadTimeout = 0 * time.Second

	if err := c.Validate(); err == nil {
		t.Error("expected error for non-positive read timeout, got nil")
	}
}
