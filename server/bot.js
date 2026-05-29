const BOT_NAMES = ['Bot Alpha', 'Bot Beta', 'Bot Gamma', 'Bot Delta', 'Bot Echo', 'Bot Zeta'];

class BotAI {
    static getValidMoves(game, player) {
        if (!game || !player) return [];
        const topCard = game.discardPile[game.discardPile.length - 1];
        return player.hand
            .map((card, index) => ({ card, index }))
            .filter(item => game.canPlayCard(item.card, topCard));
    }

    static evaluateTurn(game, socketHandler, botPlayer) {
        if (!game || !botPlayer || game.currentPlayer.id !== botPlayer.id) return;
        
        console.log(`🤖 Bot ${botPlayer.name} is evaluating turn...`);
        
        // Ensure bot is not stuck waiting for color
        if (game.waitingForColorChoice) {
            this.chooseWildColor(game, socketHandler, botPlayer);
            return;
        }

        const validMoves = this.getValidMoves(game, botPlayer);
        
        if (validMoves.length > 0) {
            const move = this.selectBestMove(validMoves, game.currentSide);
            
            // Check if UNO needs to be called (before playing 2nd to last card)
            if (botPlayer.hand.length === 2) {
                console.log(`🤖 Bot ${botPlayer.name} calling UNO!`);
                socketHandler.handleSayUno({ id: botPlayer.id, emit: () => {} }, { roomCode: game.roomCode });
            }

            console.log(`🤖 Bot ${botPlayer.name} plays card index ${move.index}`);
            socketHandler.handlePlayCard({ id: botPlayer.id, emit: () => {} }, { roomCode: game.roomCode, cardIndex: move.index });
            
            if (game.waitingForColorChoice) {
                setTimeout(() => {
                    this.chooseWildColor(game, socketHandler, botPlayer);
                }, 600);
            }
        } else {
            if (!game.hasDrawnCard) {
                console.log(`🤖 Bot ${botPlayer.name} draws a card`);
                socketHandler.handleDrawCard({ id: botPlayer.id, emit: () => {} }, { roomCode: game.roomCode });
                
                // If it was a penalty draw, the turn ended immediately. 
                // Only normal draws require further action.
                if (game.currentPlayer.id === botPlayer.id) {
                    setTimeout(() => {
                        const newValidMoves = this.getValidMoves(game, botPlayer);
                        if (newValidMoves.length > 0) {
                            const move = newValidMoves[newValidMoves.length - 1]; // Play drawn card
                            console.log(`🤖 Bot ${botPlayer.name} plays the drawn card!`);
                            if (botPlayer.hand.length === 2) {
                                socketHandler.handleSayUno({ id: botPlayer.id, emit: () => {} }, { roomCode: game.roomCode });
                            }
                            socketHandler.handlePlayCard({ id: botPlayer.id, emit: () => {} }, { roomCode: game.roomCode, cardIndex: move.index });
                            if (game.waitingForColorChoice) {
                                setTimeout(() => this.chooseWildColor(game, socketHandler, botPlayer), 600);
                            }
                        } else {
                            console.log(`🤖 Bot ${botPlayer.name} ends turn after drawing`);
                            socketHandler.handleEndTurn({ id: botPlayer.id, emit: () => {} }, { roomCode: game.roomCode });
                        }
                    }, 800);
                }
            }
        }
    }
    
    static selectBestMove(validMoves, currentSide) {
        // Sort to put wild cards last so bot saves them for when stuck
        return validMoves.sort((a, b) => {
            const cardA = a.card[currentSide];
            const cardB = b.card[currentSide];
            const aIsWild = cardA.color === 'wild' ? 1 : 0;
            const bIsWild = cardB.color === 'wild' ? 1 : 0;
            return aIsWild - bIsWild;
        })[0];
    }

    static chooseWildColor(game, socketHandler, botPlayer) {
        if (!game.waitingForColorChoice) return;
        
        // Find most common color in hand
        const colors = { blue: 0, green: 0, red: 0, yellow: 0, pink: 0, teal: 0, orange: 0, purple: 0 };
        botPlayer.hand.forEach(c => {
            const side = c[game.currentSide];
            if (side.color !== 'wild') {
                colors[side.color] = (colors[side.color] || 0) + 1;
            }
        });
        
        let bestColor = null;
        let maxCount = -1;
        const validColors = game.currentSide === 'light' ? ['blue', 'green', 'red', 'yellow'] : ['pink', 'teal', 'orange', 'purple'];
        
        validColors.forEach(color => {
            if (colors[color] > maxCount) {
                maxCount = colors[color];
                bestColor = color;
            }
        });
        
        if (!bestColor || maxCount === 0) {
            bestColor = validColors[Math.floor(Math.random() * validColors.length)];
        }
        
        console.log(`🤖 Bot ${botPlayer.name} chooses wild color: ${bestColor}`);
        socketHandler.handleWildColor({ id: botPlayer.id, emit: () => {} }, { roomCode: game.roomCode, color: bestColor });
    }
}

module.exports = { BotAI, BOT_NAMES };
