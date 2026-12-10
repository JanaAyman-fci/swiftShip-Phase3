package main

import (
	"github.com/gin-gonic/gin"
	"net/http"
	"os"
	"strings"
	"toolsProject/backend/handlers"
	"toolsProject/backend/middleware"
	"toolsProject/backend/routes"
)

func main() {
	ConnectDatabase()
	defer DB.Close()

	// CORS_ORIGINS can be a comma-separated list of allowed origins.
	// Defaults to both the containerised frontend (port 80) and
	// the local dev server (port 4200) so the app works in both environments.
	allowedOrigins := os.Getenv("CORS_ORIGINS")
	if allowedOrigins == "" {
		allowedOrigins = "http://localhost,http://localhost:80,http://localhost:4200"
	}
	originList := strings.Split(allowedOrigins, ",")

	router := gin.Default()
	router.Use(func(c *gin.Context) {
		origin := c.Request.Header.Get("Origin")
		// Allow wildcard "*" or match against comma-separated whitelist.
		allowed := originList[0]
		for _, o := range originList {
			trimmed := strings.TrimSpace(o)
			if trimmed == "*" {
				allowed = "*"
				break
			}
			if trimmed == origin {
				allowed = origin
				break
			}
		}
		c.Header("Access-Control-Allow-Origin", allowed)
		c.Header("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
		c.Header("Access-Control-Allow-Headers", "Origin, Content-Type, Authorization")
		if c.Request.Method == "OPTIONS" {
			c.AbortWithStatus(204)
			return
		}
		c.Next()
	})
	router.GET("/api/health", func(c *gin.Context) { c.JSON(200, gin.H{"message": "Delivery API is running"}) })
	router.GET("/api/ready", func(c *gin.Context) {
		if err := DB.Ping(); err != nil {
			c.JSON(http.StatusServiceUnavailable, gin.H{"status": "not ready", "error": err.Error()})
			return
		}
		c.JSON(http.StatusOK, gin.H{"status": "ready", "database": "connected"})
	})
	router.GET("/api/track/:trackingNumber", handlers.TrackShipment(DB))
	router.GET("/api/track/:trackingNumber/history", handlers.GetShipmentHistory(DB))
	auth := router.Group("/api/auth")
	auth.POST("/register", handlers.Register(DB))
	auth.POST("/login", handlers.Login(DB))
	api := router.Group("/api")
	api.Use(middleware.AuthMiddleware())
	api.GET("/me", func(c *gin.Context) {
		uid, _ := c.Get("userID")
		var name, phone, role string
		err := DB.QueryRow(`SELECT name,phone,role FROM users WHERE id=?`, uid).Scan(&name, &phone, &role)
		if err != nil {
			c.JSON(http.StatusUnauthorized, gin.H{"message": "User no longer exists"})
			return
		}
		c.JSON(200, gin.H{"id": uid, "name": name, "phone": phone, "role": role})
	})
	routes.RegisterShipmentRoutes(api, DB)
	routes.RegisterCourierRoutes(api, DB)
	routes.RegisterAdminRoutes(api, DB)
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	if err := router.Run(":" + port); err != nil {
		panic(err)
	}
}
