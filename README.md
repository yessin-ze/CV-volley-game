# Volleyball Party Game (with Computer Vision Controls)

A fast-paced **2D 4-Player (2v2) Arcade Volleyball Party Game** built in **Godot 4**, featuring an optional **Computer Vision (CV) body-pose controller** in Python so players can receive, block, and spike using a webcam instead of keyboard buttons.

> Inspired by *EyeToy: Play* (2003) and built for a university booth challenge.  
> Read the full CV development log here: [**CV_for_volley-game/DEVLOG.md**](CV_for_volley-game/DEVLOG.md)

---

## Features

- **2v2 Arcade Volleyball:** Fast-paced local multiplayer with bots/players, combo meter, serve drones, and scoreboard drones.
- **Hybrid Input:** Play with a keyboard or use real-time body pose detection via webcam.
- **Zero-Copy CV Pipeline:** Python (`OpenCV` + `MediaPipe` + `NumPy`) splits the webcam feed and streams pose actions (`receive`, `block`, `spike`) to Godot over **UDP** (`port 4242` via `UDPController.gd`).

---

## Requirements

### Game (Godot)
- **Godot Engine 4.7** with **.NET (C#) support** (see `project.godot` and `volleyball-game.sln`)

### Computer Vision Controller (Optional)
- **Python 3.10+** and a **webcam**
- Python dependencies listed in [`CV_for_volley-game/requirements.txt`](CV_for_volley-game/requirements.txt):
  - `opencv-python>=4.8.0`
  - `mediapipe>=0.10.0`
  - `numpy>=1.24.0`

---

## Getting Started

### 1. Run the Godot Project
1. Clone this repository:
   ```bash
   git clone https://github.com/yessin-ze/yessin-ze-https-github.com-yessin-ze-volley-game.git
   cd yessin-ze-https-github.com-yessin-ze-volley-game
   ```
2. Open the project in **Godot 4.7 (.NET)** by selecting `project.godot`.
3. Press **F5** (or click **Run**) to launch the main scene (`wednesday_noon.tscn`).

### 2. Set Up the CV Controller (Optional)
```bash
cd CV_for_volley-game
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate
pip install -r requirements.txt
python cv_controller.py
```
`UDPController.gd` listens on UDP port `4242` and can also auto-spawn `cv_control_test.py` when enabled.

---

## Keyboard Controls

| Player | Receive | Block | Spike |
| :--- | :---: | :---: | :---: |
| **Player 1** | `C` | `X` | `V` |
| **Player 2** | `I` | `O` | `P` |
| **Player 3** | `J` | `K` | `L` |
| **Player 4** | `Left` / `Numpad 1` | `Down` / `Numpad 2` | `Right` / `Numpad 3` |

---

## Contributing

Contributions, bug fixes, and gameplay/CV improvements are very welcome! Feel free to open an issue or submit a pull request.
