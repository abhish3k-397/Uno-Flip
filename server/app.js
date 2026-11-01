const express = require('express');
const http = require('http');
const socketIo = require('socket.io');
const path = require('path');
const compression = require('compression');

const GameManager = require('./game');
const SocketHandler = require('./socket');
const config = require('./config');
const prometheus = require('prom-client');

// Initialize Prometheus metrics
const register = new prometheus.Registry();
prometheus.collectDefaultMetrics({ register });

// Custom metric for active games
const activeGamesGauge = new prometheus.Gauge({
    name: 'uno_active_games',
    help: 'Number of active Uno Flip games',
    registers: [register]
});

// Custom metric for connected players (set at scrape time from engine.clientsCount)
const connectedPlayersGauge = new prometheus.Gauge({
    name: 'uno_connected_players',
    help: 'Number of Socket.IO clients currently connected',
    registers: [register]
});

class UnoServer {
    constructor() {
        this.app = express();
        this.server = http.createServer(this.app);

        // Use configured allowed origins if non-empty; fall back to '*' so
        // default behaviour is unchanged when ALLOWED_ORIGINS is not set.
        const corsOrigin = config.allowedOrigins.length > 0
            ? config.allowedOrigins
            : '*';

        this.io = socketIo(this.server, {
            cors: {
                origin: corsOrigin,
                methods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS']
            }
        });

        this.gameManager = new GameManager();
        this.socketHandler = new SocketHandler(this.io, this.gameManager);

        this.setupExpress();
        this.setupRoutes();
    }

    setupExpress() {
        this.app.use(express.json());
        // gzip compression
        this.app.use(compression());
        // Static assets with caching
        this.app.use(express.static(path.join(__dirname, '../public'), {
            setHeaders: (res, filePath) => {
                const ext = path.extname(filePath).toLowerCase();
                if (ext === '.html') {
                    res.setHeader('Cache-Control', 'no-cache');
                } else if (ext === '.js' || ext === '.css') {
                    res.setHeader('Cache-Control', 'no-cache'); // 7 days
                } else if (ext === '.png' || ext === '.jpg' || ext === '.jpeg' || ext === '.gif' || ext === '.webp' || ext === '.svg') {
                    res.setHeader('Cache-Control', 'public, max-age=31536000, immutable'); // 1 year
                }
            }
        }));
    }

    setupRoutes() {
        this.app.get('/', (req, res) => {
            res.sendFile(path.join(__dirname, '../public/index.html'));
        });

        this.app.get('/api/games', (req, res) => {
            const games = this.gameManager.getActiveGames();
            res.json({ games });
        });

        // Health check endpoint — extended for monitoring without removing existing fields
        this.app.get('/health', (req, res) => {
            res.json({
                status: 'OK',
                application: 'UNO-FLIP',
                uptime: process.uptime(),
                timestamp: new Date().toISOString()
            });
        });

        // Prometheus metrics endpoint
        this.app.get('/metrics', async (req, res) => {
            try {
                // Update custom metrics before serving
                const games = this.gameManager.getActiveGames();
                activeGamesGauge.set(games.length);
                connectedPlayersGauge.set(this.io.engine.clientsCount);

                res.set('Content-Type', register.contentType);
                res.end(await register.metrics());
            } catch (ex) {
                res.status(500).end(ex);
            }
        });
    }

    start(port = 3000) {
        this.app.set('trust proxy', 1);
        this.server.listen(port, '0.0.0.0', () => {
            console.log(`🚀 UNO Flip Server running on port ${port}`);
            console.log(`📱 Access the game at: http://localhost:${port}`);
        });
    }
}

// Start the server
const server = new UnoServer();
server.start(config.port);

module.exports = UnoServer;
