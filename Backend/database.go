package main

import (
	"database/sql"
	"fmt"
	"log"
	"os"
	"strings"
	"time"

	_ "github.com/go-sql-driver/mysql"
)

var DB *sql.DB

// readSecret reads a value from a Podman/Docker secret file when the env var
// points to a file path (e.g. DB_PASSWORD_FILE=/run/secrets/db_password).
// If the plain env var is already set it is returned as-is.
func readSecret(envKey, fileEnvKey string) string {
	// 1. Try the plain env var first
	if val := os.Getenv(envKey); val != "" {
		return val
	}
	// 2. Fall back to reading from a secret file
	if path := os.Getenv(fileEnvKey); path != "" {
		data, err := os.ReadFile(path)
		if err != nil {
			log.Fatalf("Cannot read secret file %s: %v", path, err)
		}
		return strings.TrimSpace(string(data))
	}
	return ""
}

// loadSecretsIntoEnv resolves DB_DSN and JWT_SECRET from plain env vars or
// Podman secret files and exports them as plain env vars so the rest of the
// application code can use os.Getenv() without any changes.
func loadSecretsIntoEnv() {
	// ── JWT_SECRET ────────────────────────────────────────────────────────
	jwtSecret := readSecret("JWT_SECRET", "JWT_SECRET_FILE")
	if jwtSecret == "" {
		log.Fatal("JWT_SECRET is not configured (set JWT_SECRET or JWT_SECRET_FILE)")
	}
	os.Setenv("JWT_SECRET", jwtSecret)

	// ── DB_DSN ────────────────────────────────────────────────────────────
	// Allow DB_DSN to be provided whole, OR assembled from components:
	//   DB_USER, DB_PASSWORD / DB_PASSWORD_FILE, DB_HOST, DB_PORT, DB_NAME
	dsn := os.Getenv("DB_DSN")
	if dsn == "" {
		user := os.Getenv("DB_USER")
		pass := readSecret("DB_PASSWORD", "DB_PASSWORD_FILE")
		host := os.Getenv("DB_HOST")
		port := os.Getenv("DB_PORT")
		name := os.Getenv("DB_NAME")

		if user == "" || pass == "" || host == "" || name == "" {
			log.Fatal("DB_DSN is not set. Provide either DB_DSN or " +
				"DB_USER + DB_PASSWORD[_FILE] + DB_HOST + DB_PORT + DB_NAME")
		}
		if port == "" {
			port = "3306"
		}
		dsn = fmt.Sprintf("%s:%s@tcp(%s:%s)/%s?parseTime=true",
			user, pass, host, port, name)
	}
	os.Setenv("DB_DSN", dsn)
}

func ConnectDatabase() {
	loadSecretsIntoEnv()

	dsn := os.Getenv("DB_DSN")

	var err error
	// Retry up to 10 times – MySQL container may still be initialising
	for i := 1; i <= 10; i++ {
		DB, err = sql.Open("mysql", dsn)
		if err == nil {
			err = DB.Ping()
		}
		if err == nil {
			log.Println("✅ Connected to MySQL successfully!")
			return
		}
		log.Printf("⏳ DB not ready (attempt %d/10): %v – retrying in 3s…", i, err)
		time.Sleep(3 * time.Second)
	}
	log.Fatal("❌ Failed to connect to MySQL after 10 attempts:", err)
}
