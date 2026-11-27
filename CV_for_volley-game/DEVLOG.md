# Using Computer Vision as Control for a Party Video Game

This project is inspired by one of my favorite childhood games for the PS2, *EyeToy: Play* (2003), where players use a camera to play various mini-games. While the original did not use computer vision by our modern definition, I wanted to build something similar using modern technology.

I am building a fast-paced **2D 4-Player (2v2) Arcade Volleyball Party Game** for a university booth challenge. This part of the project focuses on **building the Computer Vision (CV) input system** in Python to replace keyboard buttons with real-time body pose detection, and connecting it to Godot via **UDP sockets**.

---

## Step 0: Planning

The project is structured into five phases:

- **Phase 1:** Python Environment & Camera Hardware Calibration
- **Phase 2:** Pose Detection & Heuristic Calibration (`cv_controller.py` Core)
- **Phase 3:** Booth Visual Overlay & UDP Broadcaster
- **Phase 4:** Godot 4 UDP Receiver & Hybrid Input Integration (`UDPController.gd`)
- **Phase 5:** One-Click Booth Launcher & Packaging

---

## Step 1: Setting Up the Environment

We are using three main Python libraries:

- **`opencv-python`**: Pulls raw video frames from a Linux webcam and splits them in two (one half for each player).
- **`mediapipe`**: Takes an image crop from OpenCV and locates 33 specific 3D body joints (landmarks) in under 15 milliseconds on a standard CPU—ideal for real-time gameplay.
  - Reference: [Pose landmarks in MediaPipe Pose Landmark Model](https://www.researchgate.net/figure/Pose-landmarks-in-MediaPipe-Pose-Landmark-Model_fig1_369058814)
- **`numpy`**: OpenCV represents every video frame as a 3D NumPy matrix of pixels (`Height × Width × Color`). When we split the screen in half with `frame[:, :mid_x]`, it is a zero-copy NumPy array slice—meaning splitting the camera feed for two players takes 0 milliseconds of extra CPU time.

---

## Step 2: How Our Implementation Pipeline Works (Frame by Frame)

This is the hardest step. Here is what the code does each frame:

1. **Capture & Split:** We grab a `640×480` frame from the webcam, mirror it horizontally (`cv2.flip`), and split it down the middle using NumPy (`x = 320`).
2. **Pose Landmarks:** For each player's half-screen, MediaPipe outputs normalized `(x, y)` coordinates ranging from `0.0` to `1.0` to track each joint.
3. **Heuristic Move Detection:** As much as I wanted to use machine learning and train a classifier for each move (`block`, `receive`, `SPIKE!`, `neutral`), it is not practical here and would cause more problems than it solves—such as input delay ruining the player experience. Instead, we compare joint locations directly:
   - **Body-Size Normalization:** First, we measure `torso_height = abs(hip.y - shoulder.y)`. Whether a visitor stands close to the webcam or far back, or is tall or short, dividing distances by `torso_height` keeps the trigger zones consistent.
   - **SPIKE Check:** Is one wrist significantly higher than the nose (`wrist.y < nose.y`) while the other wrist is down below the chest (`wrist.y > shoulder.y`)?
   - **BLOCK Check:** Are both wrists raised above the nose (`l_wrist.y < nose.y and r_wrist.y < nose.y`)?
   - **RECEIVE Check:** Are the wrists close together (`wrist_distance < 0.45 * torso_height`) AND both wrists below chest level (`wrist.y > mid_shoulder_y + 0.3 * torso_height`)?

---

## Step 3: Booth Visual Overlay & UDP Broadcaster

We built a simple Booth Visual Overlay for now: **blue** for receive, **red** for spike, and **orange** for pass/block. I plan to make it more visually appealing for the actual booth, but for our prototype and proof of concept, this is plenty.

---

## Step 4: Godot 4 UDP Receiver

We created a node in Godot (`UDPController.gd`) whose sole purpose is to listen for the UDP packets coming from our Python script and update each player's state accordingly.
