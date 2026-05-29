class GameManager {
    constructor() {
        this.games = new Map(); // roomCode -> Game
        this.playerGameMap = new Map(); // playerId -> roomCode
    }

    generateRoomCode() {
        const characters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
        let result = '';
        for (let i = 0; i < 6; i++) {
            result += characters.charAt(Math.floor(Math.random() * characters.length));
        }
        return result;
    }

    createGame(hostPlayer) {
        const roomCode = this.generateRoomCode();
        const game = new UnoGame(roomCode);
        
        game.addPlayer(hostPlayer);
        this.games.set(roomCode, game);
        this.playerGameMap.set(hostPlayer.id, roomCode);
        
        console.log(`🎮 Game created: ${roomCode} by ${hostPlayer.name}`);
        return game;
    }

    joinGame(roomCode, player) {
        const game = this.games.get(roomCode);
        if (!game) {
            throw new Error('Game not found');
        }

        if (game.players.length >= 6) {
            throw new Error('Game is full (max 6 players)');
        }

        if (game.gameStarted) {
            throw new Error('Game has already started');
        }

        // Idempotent join: if this player (by socket id) is already in the game, return game without adding again
        const alreadyInGame = game.players.some(p => p.id === player.id);
        if (!alreadyInGame) {
            game.addPlayer({
                id: player.id,
                name: player.name,
                isBot: player.isBot
            });
        }
        this.playerGameMap.set(player.id, roomCode);
        
        console.log(`👤 ${player.name} joined game: ${roomCode}`);
        return game;
    }

    getGameByRoomCode(roomCode) {
        return this.games.get(roomCode);
    }

    getGameByPlayerId(playerId) {
        const roomCode = this.playerGameMap.get(playerId);
        return roomCode ? this.games.get(roomCode) : null;
    }

    removePlayer(playerId) {
        const roomCode = this.playerGameMap.get(playerId);
        if (!roomCode) return null;

        const game = this.games.get(roomCode);
        if (!game) return null;

        const player = game.removePlayer(playerId);
        this.playerGameMap.delete(playerId);

        // Clean up empty games
        if (game.players.length === 0) {
            this.games.delete(roomCode);
            console.log(`🗑️  Game ${roomCode} deleted (no players)`);
        }

        return { game, player };
    }

    getActiveGames() {
        return Array.from(this.games.entries()).map(([roomCode, game]) => ({
            roomCode,
            playerCount: game.players.length,
            gameStarted: game.gameStarted
        }));
    }
}

class UnoGame {
    constructor(roomCode) {
        this.roomCode = roomCode;
        this.players = [];
        this.deck = [];
        this.discardPile = [];
        // Keep track of the most recently played card on each side so flipping restores the correct top card
        this.lastPlayed = { light: null, dark: null };
        this.currentSide = 'light';
        this.currentPlayerIndex = 0;
        this.direction = 1;
        this.gameStarted = false;
        this.gameOver = false;
        this.waitingForColorChoice = false;
        this.hasDrawnCard = false;
        this.pendingDrawCount = 0; // Accumulated draw penalty to be taken by next player unless stacked
        this.pendingDrawType = null; // 'draw1' | 'wilddraw2' | 'draw5' when stacking is active
        this.drawUntilColor = null; // For wilddrawcolor - draw until this color is found
        this.cardIdCounter = 0; // Counter-based unique card IDs
        
        this.initializeDeck();
    }

    // Deck Management
    initializeDeck() {
        this.deck = [];
        // Definitions for both sides
        const lightColors = ['red', 'blue', 'green', 'yellow'];
        const darkColors = ['teal', 'orange', 'pink', 'purple'];

        // Helper to create a double-sided card
        const makeCard = (light, dark) => ({
            id: `card_${++this.cardIdCounter}`,
            light,
            dark,
            // The current side is tracked globally
        });

        // Number cards (1-9) — NOTE: 0 card removed for Uno Flip variant
        lightColors.forEach((lc, i) => {
            const dc = darkColors[i];
            // Two of each 1-9 per color
            for (let n = 1; n <= 9; n++) {
                this.deck.push(makeCard({ color: lc, value: n.toString() }, { color: dc, value: n.toString() }));
                this.deck.push(makeCard({ color: lc, value: n.toString() }, { color: dc, value: n.toString() }));
            }
        });
        // Action cards (2 of each per color) including FLIP (color-specific)
        lightColors.forEach((lc, i) => {
            const dc = darkColors[i];
            const lightActions = ['skip', 'reverse', 'draw1', 'flip'];
            const darkActions = ['skipeveryone', 'reverse', 'draw5', 'flip'];
            lightActions.forEach((la, idx) => {
                const da = darkActions[idx];
                this.deck.push(makeCard({ color: lc, value: la }, { color: dc, value: da }));
                this.deck.push(makeCard({ color: lc, value: la }, { color: dc, value: da }));
            });
        });
        // Wilds (4 of each type). NOTE: wild draw4 removed; dark-side retains wilddrawcolor
        for (let i = 0; i < 4; i++) {
            // one plain wild (light: wild, dark: wild)
            this.deck.push(makeCard({ color: 'wild', value: 'wild' }, { color: 'wild', value: 'wild' }));
            // one wild that is light-side wilddraw2 and dark-side wilddrawcolor
            this.deck.push(makeCard({ color: 'wild', value: 'wilddraw2' }, { color: 'wild', value: 'wilddrawcolor' }));
        }

        this.shuffleDeck();
    }

    createCard(color, value, side) {
        return {
            id: `card_${++this.cardIdCounter}`,
            color: color,
            value: value,
            side: side
        };
    }

    shuffleDeck() {
        for (let i = this.deck.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            [this.deck[i], this.deck[j]] = [this.deck[j], this.deck[i]];
        }
    }

    // Player Management
    addPlayer(playerData) {
        const player = {
            id: playerData.id,
            name: playerData.name,
            hand: [],
            hasUno: false,
            isHost: this.players.length === 0,
            isBot: playerData.isBot || false
        };
        this.players.push(player);
        return player;
    }

    removePlayer(playerId) {
        const playerIndex = this.players.findIndex(p => p.id === playerId);
        if (playerIndex === -1) return null;

        const player = this.players[playerIndex];
        
        // Return player's cards to deck — reset any wild cards that had their color mutated
        player.hand.forEach(card => {
            if (card.chosenColor) delete card.chosenColor;
            if (card.light && (card.light.value === 'wild' || card.light.value === 'wilddraw2')) {
                card.light.color = 'wild';
            }
            if (card.dark && (card.dark.value === 'wild' || card.dark.value === 'wilddrawcolor')) {
                card.dark.color = 'wild';
            }
        });
        this.deck.push(...player.hand);
        this.shuffleDeck();
        
        this.players.splice(playerIndex, 1);

        // Adjust current player index if needed
        if (this.gameStarted) {
            if (playerIndex < this.currentPlayerIndex) {
                this.currentPlayerIndex--;
            }
            if (this.currentPlayerIndex >= this.players.length) {
                this.currentPlayerIndex = 0;
            }
            
            // If it was the current player's turn, move to next player
            if (playerIndex === this.currentPlayerIndex) {
                this.nextTurn();
            }
        }

        return player;
    }

    // Game Flow
    startGame() {
        if (this.players.length < 2) {
            throw new Error('Need at least 2 players to start');
        }

        if (this.gameStarted) {
            throw new Error('Game has already started');
        }

        this.gameStarted = true;
        this.gameOver = false;
        this.dealCards();
        this.startFirstTurn();
        
        console.log(`🎲 Game started in room: ${this.roomCode}`);
    }

    dealCards() {
        this.players.forEach(player => {
            player.hand = [];
            player.hasUno = false;
            for (let i = 0; i < 7; i++) {
                player.hand.push(this.drawCard());
            }
        });
    }

    startFirstTurn() {
        // Place first card on discard pile (ensure it's not a wild on current side)
        let firstCard;
        do {
            firstCard = this.drawCard();
            const sideProps = this.currentSide === 'light' ? firstCard.light : firstCard.dark;
            if (sideProps.color !== 'wild') break;
            // eslint-disable-next-line no-constant-condition
        } while (true);

        this.discardPile.push(firstCard);
        // record the first card as last played for the starting side
        this.lastPlayed[this.currentSide] = firstCard;
        this.currentPlayerIndex = Math.floor(Math.random() * this.players.length);
    }

    drawCard() {
        if (this.deck.length === 0) {
            this.reshuffleDiscardPile();
        }
        if (this.deck.length === 0) {
            return null;
        }
        return this.deck.pop();
    }

    reshuffleDiscardPile() {
        // Always attempt to compact the discard pile; if not enough cards, do nothing.
        const total = this.discardPile.length;
        if (total <= 2) return;

        const bottomCard = this.discardPile[0];
        const topCard = this.discardPile[total - 1];
        const middleCards = this.discardPile.slice(1, total - 1);

        // Reset discard pile to keep bottom and top (in that order)
        this.discardPile = [bottomCard, topCard];

        // Reset wild cards back to their original 'wild' color before reinserting.
        // When a player chooses a color on a wild card, sideProps.color gets mutated
        // (e.g. from 'wild' to 'red'). We must undo that so these cards don't
        // appear as "red wild" in players' hands after reshuffle.
        middleCards.forEach(card => {
            // Reset chosenColor metadata
            if (card.chosenColor) {
                delete card.chosenColor;
            }
            // Reset light side: if the value is a wild variant, color must be 'wild'
            if (card.light) {
                const lv = card.light.value;
                if (lv === 'wild' || lv === 'wilddraw2') {
                    card.light.color = 'wild';
                }
            }
            // Reset dark side: if the value is a wild variant, color must be 'wild'
            if (card.dark) {
                const dv = card.dark.value;
                if (dv === 'wild' || dv === 'wilddrawcolor') {
                    card.dark.color = 'wild';
                }
            }
        });

        // Insert middle cards back into the deck at random positions for organic distribution
        middleCards.forEach(card => {
            const insertIndex = Math.floor(Math.random() * (this.deck.length + 1));
            this.deck.splice(insertIndex, 0, card);
        });

        // Ensure lastPlayed for the current side still points to the top card
        this.lastPlayed[this.currentSide] = topCard;
        console.log(`♻️  Compacted discard: moved ${middleCards.length} cards to deck. Deck now has ${this.deck.length} cards`);
    }

    // Game Actions
    playCard(playerId, cardIndex) {
        const player = this.players.find(p => p.id === playerId);
        if (!player) {
            throw new Error('Player not found');
        }

        if (this.currentPlayer.id !== playerId) {
            throw new Error("It's not your turn");
        }

        if (this.waitingForColorChoice) {
            throw new Error('Please choose a color for your wild card first');
        }

        if (cardIndex < 0 || cardIndex >= player.hand.length) {
            throw new Error('Invalid card index');
        }

    const rawCard = player.hand[cardIndex];
    const rawTopCard = this.getRawTopCard();

        const cardSideProps = this.currentSide === 'light' ? rawCard.light : rawCard.dark;
        const topCardSideProps = this.currentSide === 'light' ? rawTopCard.light : rawTopCard.dark;

        console.log(`🎯 Player ${player.name} trying to play ${cardSideProps.color} ${cardSideProps.value} on ${topCardSideProps.color} ${topCardSideProps.value}`);

        if (!this.canPlayCard(rawCard, rawTopCard)) {
            throw new Error(`Cannot play this card - must match color (${topCardSideProps.color}) or value (${topCardSideProps.value})`);
        }

        // Remove card from player's hand
        const playedCard = player.hand.splice(cardIndex, 1)[0];
        player.hasUno = player.hand.length === 1;
        
        // Add to discard pile (we will compact only after we're sure the play stands)
        this.discardPile.push(playedCard);
        // Record the played card as the last played on the current side so flipping restores it
        this.lastPlayed[this.currentSide] = playedCard;

        // Reset drawn card state
        this.hasDrawnCard = false;

        console.log(`✅ ${player.name} successfully played ${cardSideProps.color} ${cardSideProps.value}`);

        // If this play would leave the player with 0 cards and it's a power card (e.g., FLIP),
        // invalidate the play: return the card, force a draw, and do NOT trigger its effect (no flip).
        if (player.hand.length === 0) {
            const isPowerCard = ['skip', 'reverse', 'draw1', 'flip', 'wild', 'wilddraw2', 'skipeveryone', 'draw5', 'wilddrawcolor'].includes(cardSideProps.value);
            if (isPowerCard) {
                // Undo discard
                this.discardPile.pop();
                // Return played card to player's hand
                player.hand.push(playedCard);
                // Force draw one card
                const drawnCard = this.drawCard();
                if (drawnCard) player.hand.push(drawnCard);
                player.hasUno = false;
                // Reset lastPlayed to the actual current top
                const currentTop = this.getRawTopCard();
                this.lastPlayed[this.currentSide] = currentTop;

                return {
                    success: false,
                    message: 'You cannot win with a power card! You drew a card instead.',
                    gameOver: false,
                    playedCard: null,
                    requiresColorChoice: false
                };
            }
        }

        // Handle special cards (safe now that the play is validated)
        this.handleSpecialCard({
            color: cardSideProps.color,
            value: cardSideProps.value
        });

        // Check for win (only non-power cards can win)
        if (player.hand.length === 0) {
            this.gameOver = true;
            return { 
                success: true, 
                gameOver: true, 
                winner: player, 
                playedCard: { color: cardSideProps.color, value: cardSideProps.value, side: this.currentSide },
                requiresColorChoice: false
            };
        }

        // For wild-colored cards (except FLIP), wait for color choice before moving to next turn
        if (cardSideProps.color === 'wild' && cardSideProps.value !== 'flip') {
            this.waitingForColorChoice = true;
            return { 
                success: true, 
                gameOver: false, 
                playedCard: { color: cardSideProps.color, value: cardSideProps.value, side: this.currentSide },
                requiresColorChoice: true
            };
        }

        // Move to next turn depending on the card and player count
        // For most cards we simply advance one player. Special cards adjust this behavior.
        if (cardSideProps.value === 'skip') {
            if (this.players.length === 2) {
                // In 2-player games, skip skips the opponent and returns turn to the player who played the skip
                // Do nothing: current player keeps the turn
            } else {
                // In 3+ players, skip the next player -> advance two steps
                this.nextTurn();
                this.nextTurn();
            }
        } else if (cardSideProps.value === 'reverse' && this.players.length === 2) {
            // In 2-player mode, reverse acts like a skip: current player plays again
            // Do nothing
        } else if (cardSideProps.value === 'skipeveryone') {
            // Dark-side skip everyone: current player plays again
            // Do nothing
        } else {
            // Default: advance one player
            this.nextTurn();
        }

        // Now that the play stands, compact the discard pile for performance/size
        this.reshuffleDiscardPile();

        return { 
            success: true, 
            gameOver: false, 
            playedCard: { color: cardSideProps.color, value: cardSideProps.value, side: this.currentSide },
            requiresColorChoice: false
        };
    }

    canPlayCard(card, topCard) {
        if (!card || !topCard) {
            console.log('❌ Missing card or top card');
            return false;
        }

        // If a draw-until-color is active, the current player must draw and cannot play any card
        if (this.drawUntilColor) {
            console.log(`❌ Draw-until active for color ${this.drawUntilColor}. No plays allowed.`);
            return false;
        }

        const getSideProps = (c) => {
            if (!c) return null;
            if (c.light && c.dark) {
                const sideProps = this.currentSide === 'light' ? c.light : c.dark;
                return { color: sideProps.color, value: sideProps.value, side: this.currentSide };
            }
            // Already normalized
            return c;
        };

        const cardS = getSideProps(card);
        const topS = getSideProps(topCard);

        console.log(`🃏 Checking if ${cardS.color} ${cardS.value} can be played on ${topS.color} ${topS.value}`);

        // If there is a pending draw penalty, only allow stacking with the SAME draw type
        if (this.pendingDrawCount > 0) {
            const allowed = cardS.value === this.pendingDrawType;
            if (allowed) {
                console.log(`✅ Stacking allowed with same type: ${this.pendingDrawType}`);
                return true;
            }
            console.log(`❌ Must stack a ${this.pendingDrawType} card or take penalty`);
            return false;
        }

        // Wild cards can always be played (both wild and flip) when no penalties/effects are active
        if (cardS.color === 'wild') {
            console.log('✅ Wild card can always be played');
            return true;
        }

        // Check if card matches the current game side
        if (cardS.side && cardS.side !== this.currentSide) {
            console.log(`❌ Card side mismatch: ${cardS.side} vs current ${this.currentSide}`);
            return false;
        }

        // Match color OR value (number/symbol)
        const colorMatch = cardS.color === topS.color;
        const valueMatch = cardS.value === topS.value;
        
        console.log(`🔍 Color match: ${colorMatch}, Value match: ${valueMatch}`);
        
        if (colorMatch || valueMatch) {
            console.log('✅ Card can be played - matches color or value');
            return true;
        }
        
        console.log('❌ Card cannot be played - no match found');
        return false;
    }

    // Return the raw (double-sided) top card for the current side. If discard pile is empty, fallback to lastPlayed for that side.
    getRawTopCard() {
        if (this.discardPile.length > 0) return this.discardPile[this.discardPile.length - 1];
        return this.lastPlayed[this.currentSide] || null;
    }

    handleSpecialCard(card) {
        if (!card) return;

        switch (card.value) {
            case 'skip':
                if (this.players.length === 2) {
                    // Skip returns turn to the one who played it
                    // Do nothing, current player plays again
                } else {
                    // Skip advances turn (handled in playCard)
                }
                break;
            case 'reverse':
                this.direction *= -1;
                // FIXED: Reverse behavior is now handled in playCard method
                // In 2-player: current player keeps turn (acts as skip)
                // In 3+ players: turn advances to previous player
                break;
            case 'draw1':
                // Start or add to stacking penalty for light side draw1
                this.pendingDrawCount += 1;
                this.pendingDrawType = 'draw1';
                // Turn advance handled in playCard
                break;
            case 'wilddraw2':
                // Wild Draw Two: add 2 to stacking penalty and require color choice
                this.pendingDrawCount += 2;
                this.pendingDrawType = 'wilddraw2';
                // Don't advance turn yet - wait for color choice, then advance
                break;
            case 'wilddrawcolor':
                // Dark side wild draw color - draw until you get the chosen color
                // This is handled differently - no fixed penalty, but draw until color match
                // Don't advance turn yet - wait for color choice, then advance
                break;
            case 'skipeveryone':
                // Dark side skip everyone: all other players lose a turn, current player plays again
                // Do not advance turn; keep current player (handled in playCard)
                break;
            case 'draw5':
                // Start or add to stacking penalty for dark side, then pass turn
                this.pendingDrawCount += 5;
                this.pendingDrawType = 'draw5';
                // Turn advance handled in playCard
                break;
            case 'flip':
                this.flipGame();
                break;
            case 'wild':
                // Color choice will be handled by client and updateWildColor method
                break;
        }
    }

    handleWildColorChoice(color) {
        const topCard = this.discardPile[this.discardPile.length - 1];
        if (!topCard) return;

        // Resolve side props for the current side
        const sideProps = this.currentSide === 'light' ? topCard.light : topCard.dark;

        // Only allow setting color if the top card is a wild variant
        if (sideProps && sideProps.color === 'wild') {
            // Record the chosen color specifically on the top card so clients can render the colored wild image
            // We store it at card.chosenColor (top-level) so it's independent of side props
            topCard.chosenColor = color;

            // Also update the in-side color for gameplay matching
            sideProps.color = color;

            // Handle special case for wilddrawcolor (draw until color)
            if (sideProps.value === 'wilddrawcolor') {
                // Set up draw until color for next player
                this.drawUntilColor = color;
            }

            // End wild choice state and advance turn (this passes penalty to next player)
            this.waitingForColorChoice = false;
            console.log(`🎨 Wild color chosen: ${color} on side ${this.currentSide}. topCard id=${topCard.id}`);
            console.log('🔖 lastPlayed state before nextTurn:', JSON.stringify({ light: this.lastPlayed.light?.id, dark: this.lastPlayed.dark?.id }));
            this.nextTurn();
            console.log('🔖 lastPlayed state after nextTurn:', JSON.stringify({ light: this.lastPlayed.light?.id, dark: this.lastPlayed.dark?.id }));
            // Keep discard pile compact
            this.reshuffleDiscardPile();
        }
    }

    flipGame() {
        this.currentSide = this.currentSide === 'light' ? 'dark' : 'light';
        console.log(`🔄 Game flipped to ${this.currentSide} side`);
        
        // Flip all cards in discard pile and deck
        [...this.discardPile, ...this.deck].forEach(card => {
            card.side = this.currentSide;
        });

    // Ensure the top of the discard pile corresponds to the most recently played card on the new side.
        const last = this.lastPlayed[this.currentSide];
    console.log('🔄 flipGame: lastPlayed ids:', JSON.stringify({ light: this.lastPlayed.light?.id, dark: this.lastPlayed.dark?.id }));
    console.log('🔄 discardPile ids before flip:', this.discardPile.map(c => c.id));
        if (last) {
            // Try to find the raw card in the discard pile and move it to the top
            const idx = this.discardPile.findIndex(c => c.id === last.id);
            if (idx !== -1) {
                const [card] = this.discardPile.splice(idx, 1);
                this.discardPile.push(card);
                console.log(`🔄 Moved card id=${card.id} to top of discard pile`);
            } else {
                // If it's not present (edge case), push it as the top card
                this.discardPile.push(last);
                console.log(`🔄 Pushed lastPlayed id=${last.id} onto discard pile`);
            }
        }
        console.log('🔄 discardPile ids after flip:', this.discardPile.map(c => c.id));
        // Keep only bottom and top on discard
        this.reshuffleDiscardPile();
    }

    drawCardForPlayer(playerId) {
        const player = this.players.find(p => p.id === playerId);
        if (!player) {
            throw new Error('Player not found');
        }

        if (this.currentPlayer.id !== playerId) {
            throw new Error("It's not your turn");
        }

        // Handle draw until color (wilddrawcolor effect)
        if (this.drawUntilColor) {
            const drawnCards = [];
            let drawnCard;
            do {
                drawnCard = this.drawCard();
                if (!drawnCard) {
                    // Deck depleted: end game and declare winner by fewest cards
                    const winner = this.determineWinnerByFewestCards();
                    this.gameOver = true;
                    return { type: 'gameOver', reason: 'deckDepleted', winner };
                }
                player.hand.push(drawnCard);
                drawnCards.push(drawnCard);
                
                // Check if the drawn card matches the target color on current side
                const cardSideProps = this.currentSide === 'light' ? drawnCard.light : drawnCard.dark;
                if (cardSideProps.color === this.drawUntilColor) {
                    console.log(`📥 Draw until color complete: ${player.name} drew ${drawnCards.length} cards until ${this.drawUntilColor}`);
      break;
                }
            } while (drawnCard); // Continue until we find the color or deck runs out
            
            player.hasUno = player.hand.length === 1;
            const target = this.drawUntilColor;
            this.drawUntilColor = null; // Reset the draw until color
            this.hasDrawnCard = true;
            this.nextTurn();
            return { type: 'drawUntilColor', cards: drawnCards, targetColor: target };
        }

        // If there is a pending draw penalty, the player must take it now
        if (this.pendingDrawCount > 0) {
            for (let i = 0; i < this.pendingDrawCount; i++) {
                const penaltyCard = this.drawCard();
                if (!penaltyCard) {
                    const winner = this.determineWinnerByFewestCards();
                    this.gameOver = true;
                    return { type: 'gameOver', reason: 'deckDepleted', winner };
                }
                player.hand.push(penaltyCard);
            }
            player.hasUno = player.hand.length === 1;
            console.log(`📥 Penalty applied: ${player.name} drew ${this.pendingDrawCount} cards`);
            this.pendingDrawCount = 0;
            this.pendingDrawType = null;
            this.hasDrawnCard = true;
            // After taking penalty, turn ends and passes to next
            this.nextTurn();
            return null;
        }

        // Normal draw (no pending penalty)
        const card = this.drawCard();
        if (!card) {
            const winner = this.determineWinnerByFewestCards();
            this.gameOver = true;
            return { type: 'gameOver', reason: 'deckDepleted', winner };
        }
        player.hand.push(card);
        player.hasUno = player.hand.length === 1;
        this.hasDrawnCard = true;

        // VOLUNTARY DRAW: do NOT end the player's turn automatically.
        // Return a structured result so the socket handler can notify clients appropriately.
        return { type: 'normal', card };
    }

    determineWinnerByFewestCards() {
        if (this.players.length === 0) return null;
        let winner = this.players[0];
        let minCount = winner.hand.length;
        for (let i = 1; i < this.players.length; i++) {
            const count = this.players[i].hand.length;
            if (count < minCount) {
                minCount = count;
                winner = this.players[i];
            }
        }
        return winner;
    }

    endTurn(playerId) {
        if (this.currentPlayer.id !== playerId) {
            throw new Error("It's not your turn");
        }

        const player = this.currentPlayer;
        const topCard = this.discardPile[this.discardPile.length - 1];

        // Cannot end if awaiting wild color choice
        if (this.waitingForColorChoice) {
            throw new Error('Choose a color for your wild card before ending your turn');
        }
        // Cannot end if there is a pending draw penalty to resolve
        if (this.pendingDrawCount > 0) {
            throw new Error('You must resolve the draw penalty before ending your turn');
        }

        // Determine if player has any playable card
        let canPlay = false;
        for (let card of player.hand) {
            if (this.canPlayCard(card, topCard)) {
                canPlay = true;
      break;
            }
        }

        // New rule:
        // - Allow ending the turn if player has drawn a card this turn (even if they can play)
        // - Or allow ending if they cannot play any card
        if (!this.hasDrawnCard && canPlay) {
            throw new Error('You must draw a card or play before ending your turn');
        }

        // End turn and reset drawn flag
        this.hasDrawnCard = false;
        this.nextTurn();
    }

    nextTurn() {
        if (this.players.length === 0) return;
        // FIXED: Calculate next player index considering direction
        let nextIndex = (this.currentPlayerIndex + this.direction) % this.players.length;
        
        // Handle negative indices (when direction is -1)
        if (nextIndex < 0) {
            nextIndex = this.players.length - 1;
        }
        
        this.currentPlayerIndex = nextIndex;
        console.log(`↪️  Turn passed to: ${this.currentPlayer.name} (direction: ${this.direction})`);
    }

    sayUno(playerId) {
        const player = this.players.find(p => p.id === playerId);
        if (player) {
            player.hasUno = true;
            console.log(`📢 ${player.name} called UNO!`);
        }
    }

    // Getters
    get currentPlayer() {
        if (this.players.length === 0) return null;
        return this.players[this.currentPlayerIndex];
    }

    get gameState() {
        if (this.players.length === 0 || !this.currentPlayer) {
            return {
                players: [],
                currentPlayerId: null,
                currentPlayerName: null,
                currentPlayerIndex: 0,
                currentSide: this.currentSide,
                topCard: null,
                deckCount: this.deck.length,
                direction: this.direction,
                gameStarted: this.gameStarted,
                gameOver: this.gameOver,
                roomCode: this.roomCode,
                waitingForColorChoice: false,
                hasDrawnCard: false,
                pendingDrawCount: 0,
                drawUntilColor: null
            };
        }
        const topCardRaw = this.discardPile.length > 0 ? this.discardPile[this.discardPile.length - 1] : null;
        const topCard = topCardRaw ? {
            color: (this.currentSide === 'light' ? topCardRaw.light.color : topCardRaw.dark.color),
            value: (this.currentSide === 'light' ? topCardRaw.light.value : topCardRaw.dark.value),
            side: this.currentSide,
            otherSide: {
                color: (this.currentSide === 'light' ? topCardRaw.dark.color : topCardRaw.light.color),
                value: (this.currentSide === 'light' ? topCardRaw.dark.value : topCardRaw.light.value)
            },
            // If a chosenColor was set (when a wild was played and a color chosen), include it so clients can render colored wild images
            chosenColor: topCardRaw.chosenColor || null
        } : null;
        return {
            players: this.players.map(player => ({
                id: player.id,
                name: player.name,
                handCount: player.hand.length,
                hasUno: player.hasUno,
                isCurrentPlayer: player.id === this.currentPlayer.id,
                isHost: player.isHost
            })),
            currentPlayerId: this.currentPlayer.id,
            currentPlayerName: this.currentPlayer.name,
            currentPlayerIndex: this.currentPlayerIndex,
            currentSide: this.currentSide,
            topCard: topCard,
            deckCount: this.deck.length,
            direction: this.direction,
            gameStarted: this.gameStarted,
            gameOver: this.gameOver,
            roomCode: this.roomCode,
            waitingForColorChoice: this.waitingForColorChoice,
            hasDrawnCard: this.hasDrawnCard,
            pendingDrawCount: this.pendingDrawCount,
            pendingDrawType: this.pendingDrawType,
            drawUntilColor: this.drawUntilColor
        };
    }

    getPublicGameState() {
        return this.gameState;
    }

    getPlayerHand(playerId) {
        const player = this.players.find(p => p.id === playerId);
        if (!player) return [];
        // Map double-sided cards to current side
        return player.hand.map(card => {
            const sideProps = this.currentSide === 'light' ? card.light : card.dark;
            return {
                color: sideProps.color,
                value: sideProps.value,
                side: this.currentSide
            };
        });
    }

    // Debug methods
    printGameState() {
        console.log('=== GAME STATE ===');
        console.log(`Room: ${this.roomCode}, Side: ${this.currentSide}, Turn: ${this.currentPlayer.name}`);
        console.log(`Players: ${this.players.map(p => `${p.name} (${p.hand.length} cards)`).join(', ')}`);
        console.log(`Deck: ${this.deck.length} cards, Discard: ${this.discardPile.length} cards`);
        if (this.discardPile.length > 0) {
            const topCard = this.discardPile[this.discardPile.length - 1];
            console.log(`Top card: ${topCard.color} ${topCard.value} (${topCard.side} side)`);
        }
        console.log('=================');
    }
}

module.exports = GameManager;
