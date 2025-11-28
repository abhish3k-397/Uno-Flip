# UNO Flip Web Project Synopsis

## Introduction
This project is a comprehensive web-based implementation of the popular card game "UNO Flip". Unlike the traditional UNO, this version introduces a dynamic twist with double-sided cards—a "Light" side and a "Dark" side. The application allows 2 to 6 players to compete in real-time, featuring a robust backend to handle the complex state transitions and rule logic that the Flip mechanic requires.

## Objective
The primary objective of the game mimics the classic rules: be the first player to discard all cards in your hand. Players achieve this by matching the card on the discard pile by color, number, or symbol. However, the game requires strategic adaptability as the "Flip" card can instantly invert the game state, changing the card values and available actions for everyone.

## Key Features
*   **Double-Sided Card System:** The core mechanic involves a deck where every card has two playable sides. The game state tracks which side is currently active (Light or Dark), and a "Flip" card triggers a global inversion of the deck, discard pile, and player hands.
*   **Distinct Side Mechanics:**
    *   **Light Side:** Features standard UNO rules with actions like Draw One, Skip, and Reverse.
    *   **Dark Side:** Features more aggressive penalties, including Draw Five, Skip Everyone, and a Wild Draw Color card that forces a player to draw until they find a specific color.
*   **Real-Time Multiplayer:** Built with Socket.IO to support low-latency communication, ensuring that card plays, draws, and flips are instantly reflected on all player screens.
*   **Room-Based Matchmaking:** Players can create private game rooms with unique codes, allowing for isolated concurrent game sessions on the same server.
*   **Complex Rule Enforcement:** The backend logic enforces advanced rules such as penalty stacking (e.g., stacking Draw cards) and specific winning conditions (e.g., preventing a win with a power card).

## Technical Implementation
The project is built using a modern JavaScript stack, emphasizing modularity and real-time performance.
*   **Backend:** Developed with **Node.js** and **Express**, serving as the application host and API endpoint.
*   **Game Logic Engine:** A dedicated `GameManager` class handles room creation and player mapping, while the `UnoGame` class encapsulates the entire game state, including deck shuffling, card validation, and turn management.
*   **Real-Time Networking:** **Socket.IO** is utilized for bidirectional event-based communication. Custom events (e.g., `playCard`, `joinGame`, `updateGameState`) synchronize the client logic with the server's authoritative state.
*   **Frontend:** The client side is built with vanilla **HTML/CSS/JavaScript**, ensuring a lightweight and fast user experience without the overhead of heavy frontend frameworks.

## Conclusion
The UNO Flip Web Project successfully translates a complex physical card game into a seamless digital experience. By leveraging Node.js and Socket.IO, it provides a stable and engaging multiplayer platform. The implementation of the dual-sided deck mechanic demonstrates advanced state management and rule validation, making it a robust example of real-time web game development.
