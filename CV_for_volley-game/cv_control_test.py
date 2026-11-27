import os
import sys
import platform
import signal
import argparse
import cv2
import json
import socket
import time
import threading
import subprocess
import urllib.request
import numpy as np
from collections import deque
from concurrent.futures import ThreadPoolExecutor
import mediapipe as mp
from mediapipe.tasks import python
from mediapipe.tasks.python import vision

# ==========================================
# CONFIGURATION & CONSTANTS
# ==========================================
FRAME_WIDTH = 640
FRAME_HEIGHT = 480
TARGET_FPS = 30
 
DEFAULT_UDP_IP = "127.0.0.1"
DEFAULT_UDP_PORT = 4242

DEBOUNCE_FRAMES = 2        # Consecutive frames required to trigger BLOCK / SPIKE
RECEIVE_DIST_THRESH = 0.45 # Press '+' or '-' while running to tune this live!

MODEL_FILENAME = "pose_landmarker_lite.task"
MODEL_URL = (
    "https://storage.googleapis.com/mediapipe-models/"
    "pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task"
)

# Standard MediaPipe Pose Landmark indices
NOSE = 0
L_SHOULDER, R_SHOULDER = 11, 12
L_ELBOW, R_ELBOW = 13, 14
L_WRIST, R_WRIST = 15, 16
L_HIP, R_HIP = 23, 24

UPPER_BODY_CONNECTIONS = [
    (L_SHOULDER, R_SHOULDER),
    (L_SHOULDER, L_ELBOW), (L_ELBOW, L_WRIST),
    (R_SHOULDER, R_ELBOW), (R_ELBOW, R_WRIST),
    (L_SHOULDER, L_HIP), (R_SHOULDER, R_HIP),
    (L_HIP, R_HIP)
]

STATE_COLORS = {
    "IDLE":    (180, 180, 180),  # Gray
    "RECEIVE": (255, 200, 0),    # Cyan-Blue (Wrists touching in lower body)
    "BLOCK":   (0, 165, 255),    # Orange (Both hands overhead)
    "SPIKE":   (50, 50, 255)     # Red (One hand high, one hand low)
}

PLAYER_IDS = ["P1", "P2", "P3", "P4"]
pose_history = {pid: deque(maxlen=DEBOUNCE_FRAMES) for pid in PLAYER_IDS}

_running = True

def _handle_exit_signal(sig, frame):
    global _running
    print(f"\n[INFO] Received signal {sig}. Exiting cleanly...", flush=True)
    _running = False

signal.signal(signal.SIGINT, _handle_exit_signal)
signal.signal(signal.SIGTERM, _handle_exit_signal)


# ==========================================
# HARDWARE OPTIMIZATION & THREADED CAPTURE
# ==========================================
def optimize_linux_v4l2(idx: int):
    """Disables auto-exposure dynamic framerate throttling on Linux UVC drivers."""
    if platform.system() == "Linux":
        try:
            subprocess.run(
                ["v4l2-ctl", "-d", f"/dev/video{idx}", "--set-ctrl=exposure_dynamic_framerate=0"],
                capture_output=True, timeout=0.5
            )
        except Exception:
            pass


def is_valid_color_camera(idx: int) -> bool:
    """Checks whether the device index is a true RGB color camera (not an IR sensor or metadata)."""
    if platform.system() == "Linux":
        try:
            res = subprocess.run(
                ["v4l2-ctl", "-d", f"/dev/video{idx}", "--list-formats-ext"],
                capture_output=True, text=True, timeout=1.0
            )
            out = res.stdout.upper()
            # If it only supports GREY or has no MJPG/YUYV/RGB format, it is an IR/face-auth sensor
            if "GREY" in out and "MJPG" not in out and "YUYV" not in out and "RGB" not in out:
                return False
            if "MJPG" in out or "YUYV" in out or "RGB" in out or "BGR" in out:
                return True
        except Exception:
            pass
    return True


class ThreadedCamera:
    """Asynchronous camera frame grabber that eliminates blocking I/O and latency."""
    def __init__(self, src: int):
        self.src = src
        optimize_linux_v4l2(src)
        backend = cv2.CAP_DSHOW if platform.system() == "Windows" else cv2.CAP_V4L2
        self.cap = cv2.VideoCapture(src, backend)

        self.cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
        self.cap.set(cv2.CAP_PROP_FRAME_WIDTH, FRAME_WIDTH)
        self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT, FRAME_HEIGHT)
        self.cap.set(cv2.CAP_PROP_FPS, TARGET_FPS)
        self.cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)

        self.ret, self.frame = self.cap.read()
        self.running = True
        self.lock = threading.Lock()
        self.thread = threading.Thread(target=self._capture_loop, daemon=True)
        self.thread.start()

    def _capture_loop(self):
        while self.running:
            ret, frame = self.cap.read()
            if ret and frame is not None:
                with self.lock:
                    self.ret = ret
                    self.frame = frame
            else:
                time.sleep(0.002)

    def read(self) -> tuple[bool, np.ndarray | None]:
        with self.lock:
            if not self.ret or self.frame is None:
                return False, None
            return True, self.frame.copy()

    def release(self):
        self.running = False
        if self.thread.is_alive():
            self.thread.join(timeout=0.3)
        self.cap.release()


def open_cameras(requested_count: int, cam1_idx: int | None = None, cam2_idx: int | None = None) -> list[ThreadedCamera]:
    candidate_indices = [0, 4, 1, 3, 2, 5, 6]
    opened = []
    used_indices = set()

    # 1. Camera 1
    if cam1_idx is not None and is_valid_color_camera(cam1_idx):
        try:
            cam = ThreadedCamera(cam1_idx)
            if cam.ret and cam.frame is not None:
                opened.append((cam1_idx, cam))
                used_indices.add(cam1_idx)
                print(f"[SUCCESS] Opened specified Camera 1 on /dev/video{cam1_idx}", flush=True)
        except Exception as e:
            print(f"[WARN] Failed to open specified Camera 1 ({cam1_idx}): {e}", flush=True)

    if not opened:
        for idx in candidate_indices:
            if is_valid_color_camera(idx):
                try:
                    cam = ThreadedCamera(idx)
                    if cam.ret and cam.frame is not None:
                        opened.append((idx, cam))
                        used_indices.add(idx)
                        print(f"[SUCCESS] Auto-detected Camera 1 on /dev/video{idx}", flush=True)
                        break
                    cam.release()
                except Exception:
                    pass

    if not opened:
        print("[ERROR] Could not open any valid color webcam.", flush=True)
        return []

    # 2. Camera 2 (if requested)
    if requested_count >= 2:
        if cam2_idx is not None and cam2_idx not in used_indices and is_valid_color_camera(cam2_idx):
            try:
                cam = ThreadedCamera(cam2_idx)
                if cam.ret and cam.frame is not None:
                    opened.append((cam2_idx, cam))
                    used_indices.add(cam2_idx)
                    print(f"[SUCCESS] Opened specified Camera 2 on /dev/video{cam2_idx}", flush=True)
            except Exception as e:
                print(f"[WARN] Failed to open specified Camera 2 ({cam2_idx}): {e}", flush=True)

        if len(opened) < 2:
            for idx in candidate_indices:
                if idx not in used_indices and is_valid_color_camera(idx):
                    try:
                        cam = ThreadedCamera(idx)
                        if cam.ret and cam.frame is not None:
                            opened.append((idx, cam))
                            used_indices.add(idx)
                            print(f"[SUCCESS] Auto-detected Camera 2 on /dev/video{idx}", flush=True)
                            break
                        cam.release()
                    except Exception:
                        pass

        if len(opened) < 2:
            print("[INFO] Single color camera detected. Operating 4P mode with high-speed 4-zone split.", flush=True)

    return [cam for _, cam in opened]


# ==========================================
# MODEL & TRACKER SETUP
# ==========================================
def get_model_path() -> str:
    if hasattr(sys, "_MEIPASS"):
        bundled = os.path.join(sys._MEIPASS, MODEL_FILENAME)
        if os.path.exists(bundled):
            return bundled

    local_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), MODEL_FILENAME)
    if not os.path.exists(local_path):
        print(f"[INFO] Downloading {MODEL_FILENAME} to {local_path}...", flush=True)
        urllib.request.urlretrieve(MODEL_URL, local_path)
    return local_path


def create_tracker() -> vision.PoseLandmarker:
    model_path = get_model_path()
    with open(model_path, "rb") as f:
        model_buffer = f.read()

    base_options = python.BaseOptions(model_asset_buffer=model_buffer)
    options = vision.PoseLandmarkerOptions(
        base_options=base_options,
        running_mode=vision.RunningMode.VIDEO,
        num_poses=1,
        min_pose_detection_confidence=0.5,
        min_pose_presence_confidence=0.5,
        min_tracking_confidence=0.5
    )
    return vision.PoseLandmarker.create_from_options(options)


# ==========================================
# POSE CLASSIFICATION & DRAWING
# ==========================================
def classify_pose(landmarks, receive_thresh: float) -> tuple[str, float]:
    nose = landmarks[NOSE]
    l_shoulder, r_shoulder = landmarks[L_SHOULDER], landmarks[R_SHOULDER]
    l_wrist, r_wrist = landmarks[L_WRIST], landmarks[R_WRIST]
    l_hip, r_hip = landmarks[L_HIP], landmarks[R_HIP]

    mid_shoulder_y = (l_shoulder.y + r_shoulder.y) / 2.0
    mid_hip_y = (l_hip.y + r_hip.y) / 2.0
    torso_height = max(abs(mid_hip_y - mid_shoulder_y), 0.1)

    # 2D Euclidean distance between wrists normalized by torso height
    wrist_dist = (
        ((l_wrist.x - r_wrist.x) ** 2 + (l_wrist.y - r_wrist.y) ** 2) ** 0.5
    ) / torso_height

    # 1. BLOCK: Both wrists raised above the nose
    if l_wrist.y < nose.y and r_wrist.y < nose.y:
        return "BLOCK", wrist_dist

    # 2. SPIKE: One wrist high above nose, the other down below upper chest
    left_high = l_wrist.y < (nose.y - 0.08 * torso_height)
    right_high = r_wrist.y < (nose.y - 0.08 * torso_height)
    left_low = l_wrist.y > (mid_shoulder_y + 0.20 * torso_height)
    right_low = r_wrist.y > (mid_shoulder_y + 0.20 * torso_height)

    if (left_high and right_low) or (right_high and left_low):
        return "SPIKE", wrist_dist

    # 3. RECEIVE: Both wrists touching/close together in the lower half of the body
    lower_body_y = mid_shoulder_y + 0.30 * torso_height
    both_wrists_low = (l_wrist.y > lower_body_y) and (r_wrist.y > lower_body_y)

    if both_wrists_low and (wrist_dist < receive_thresh):
        return "RECEIVE", wrist_dist

    return "IDLE", wrist_dist


def draw_skeleton(roi, landmarks, color):
    h, w, _ = roi.shape
    pts = {idx: (int(lm.x * w), int(lm.y * h)) for idx, lm in enumerate(landmarks)}

    for a, b in UPPER_BODY_CONNECTIONS:
        cv2.line(roi, pts[a], pts[b], color, 3, cv2.LINE_AA)

    for idx in (NOSE, L_SHOULDER, R_SHOULDER, L_ELBOW, R_ELBOW, L_WRIST, R_WRIST, L_HIP, R_HIP):
        radius = 6 if idx in (L_WRIST, R_WRIST) else 3
        cv2.circle(roi, pts[idx], radius, (255, 255, 255), -1, cv2.LINE_AA)
        cv2.circle(roi, pts[idx], radius, color, 2, cv2.LINE_AA)


def get_debounced_state(player_id: str, raw_state: str) -> str:
    history = pose_history[player_id]
    history.append(raw_state)

    if raw_state == "RECEIVE":
        return "RECEIVE"

    if raw_state in ("BLOCK", "SPIKE"):
        if len(history) == DEBOUNCE_FRAMES and all(s == raw_state for s in history):
            return raw_state
        return "IDLE"

    return "IDLE"


def infer_player_zone(roi: np.ndarray, pid: str, tracker, timestamp_ms: int, receive_thresh: float):
    """Runs pose inference for one player zone."""
    rgb_roi = np.ascontiguousarray(cv2.cvtColor(roi, cv2.COLOR_BGR2RGB))
    mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb_roi)
    result = tracker.detect_for_video(mp_image, timestamp_ms)

    raw_state = "IDLE"
    wrist_dist = 9.99
    landmarks = None

    if result.pose_landmarks and len(result.pose_landmarks) > 0:
        landmarks = result.pose_landmarks[0]
        raw_state, wrist_dist = classify_pose(landmarks, receive_thresh)

    final_state = get_debounced_state(pid, raw_state)
    return pid, final_state, raw_state, wrist_dist, landmarks


def render_player_zone(frame, roi, pid: str, final_state: str, raw_state: str, wrist_dist: float, landmarks, x_offset: int, zone_w: int, h: int, receive_thresh: float):
    color = STATE_COLORS[final_state]
    if landmarks:
        draw_skeleton(roi, landmarks, color)

    cv2.rectangle(frame, (x_offset + 4, 4), (x_offset + zone_w - 4, h - 4), color, 3)
    badge_w = min(230, zone_w - 14)
    cv2.rectangle(frame, (x_offset + 8, 8), (x_offset + 8 + badge_w, 68), (20, 20, 20), -1)
    cv2.putText(
        frame, f"{pid}: {final_state}", (x_offset + 14, 34),
        cv2.FONT_HERSHEY_SIMPLEX, 0.7, color, 2, cv2.LINE_AA
    )
    cv2.putText(
        frame, f"Dist: {wrist_dist:.2f} (<{receive_thresh:.2f})",
        (x_offset + 14, 56),
        cv2.FONT_HERSHEY_SIMPLEX, 0.4, (200, 200, 200), 1, cv2.LINE_AA
    )


# ==========================================
# MAIN LOOP
# ==========================================
def parse_arguments():
    parser = argparse.ArgumentParser(description="TSYP Volleyball CV Controller")
    parser.add_argument(
        "--mode",
        choices=["vs_bots", "4p", "2p", "auto"],
        default="vs_bots",
        help="Game mode: 'vs_bots' (or '2p') opens 1 camera for P1 & P2; '4p' opens 2 cameras (or 4P single cam)."
    )
    parser.add_argument("--cams", type=int, choices=[1, 2], default=None, help="Explicit camera count")
    parser.add_argument("--cam1", type=int, default=None, help="Camera index for Camera 1")
    parser.add_argument("--cam2", type=int, default=None, help="Camera index for Camera 2")
    parser.add_argument("--ip", type=str, default=DEFAULT_UDP_IP, help="UDP target IP")
    parser.add_argument("--port", type=int, default=DEFAULT_UDP_PORT, help="UDP target port")
    parser.add_argument("--no-mirror", action="store_true", help="Disable mirror flip")
    parser.add_argument("--no-gui", action="store_true", help="Disable OpenCV GUI overlay window")
    return parser.parse_args()


def main():
    global RECEIVE_DIST_THRESH, _running

    args = parse_arguments()

    target_cam_count = args.cams if args.cams is not None else (2 if args.mode == "4p" else 1)
    print(f"[INFO] Launching CV Controller. Mode: '{args.mode}', Target Cameras: {target_cam_count}", flush=True)

    trackers = {pid: create_tracker() for pid in PLAYER_IDS}
    opened_cams = open_cameras(target_cam_count, args.cam1, args.cam2)

    if not opened_cams:
        print("[ERROR] Failed to initialize webcams. Exiting.", flush=True)
        return

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    mirror_mode = not args.no_mirror

    num_active_cams = len(opened_cams)
    use_two_cams = (num_active_cams >= 2)
    single_cam_4p = (target_cam_count == 2 and not use_two_cams)

    cam1 = opened_cams[0]
    cam2 = opened_cams[1] if use_two_cams else None

    # Multi-threaded inference executor to utilize idle CPU cores
    thread_pool = ThreadPoolExecutor(max_workers=4)

    start_time = time.monotonic()
    last_timestamp_ms = 0
    prev_time = time.time()
    last_printed_payload = None

    window_title = "TSYP Volleyball CV Controller"
    gui_available = not args.no_gui and (bool(os.environ.get("DISPLAY")) or platform.system() == "Windows")
    if gui_available:
        try:
            cv2.namedWindow(window_title, cv2.WINDOW_NORMAL)
        except Exception as e:
            print(f"[WARN] OpenCV GUI unavailable ({e}). Running in headless mode.", flush=True)
            gui_available = False
    else:
        print("[INFO] GUI window disabled or no display detected. Running headless.", flush=True)

    print(f"[INFO] Broadcasting UDP to {args.ip}:{args.port}", flush=True)
    print(f"[INFO] 60 FPS Optimized Engine active (Threaded Capture + Parallel Inference)", flush=True)

    try:
        while _running:
            # Auto-exit if parent process (Godot) has terminated
            if hasattr(os, "getppid") and os.getppid() == 1:
                print("[INFO] Godot closed (parent pid == 1). Exiting.", flush=True)
                break

            ret1, frame1 = cam1.read()
            if not ret1 or frame1 is None:
                time.sleep(0.002)
                continue

            if mirror_mode:
                frame1 = cv2.flip(frame1, 1)

            if use_two_cams:
                ret2, frame2 = cam2.read()
                if not ret2 or frame2 is None:
                    time.sleep(0.002)
                    continue
                if mirror_mode:
                    frame2 = cv2.flip(frame2, 1)

            timestamp_ms = int((time.monotonic() - start_time) * 1000)
            if timestamp_ms <= last_timestamp_ms:
                timestamp_ms = last_timestamp_ms + 1
            last_timestamp_ms = timestamp_ms

            futures = []
            zone_meta = {}

            # --- CASE A: TWO SEPARATE CAMERAS ---
            if use_two_cams:
                h1, w1 = frame1.shape[:2]
                mid1 = w1 // 2
                z1 = {"P1": (frame1[:, :mid1], 0, mid1), "P2": (frame1[:, mid1:], mid1, w1 - mid1)}
                for pid, (roi, x_off, zw) in z1.items():
                    futures.append(thread_pool.submit(infer_player_zone, roi, pid, trackers[pid], timestamp_ms, RECEIVE_DIST_THRESH))
                    zone_meta[pid] = (frame1, roi, x_off, zw, h1)

                h2, w2 = frame2.shape[:2]
                mid2 = w2 // 2
                z2 = {"P3": (frame2[:, :mid2], 0, mid2), "P4": (frame2[:, mid2:], mid2, w2 - mid2)}
                for pid, (roi, x_off, zw) in z2.items():
                    futures.append(thread_pool.submit(infer_player_zone, roi, pid, trackers[pid], timestamp_ms, RECEIVE_DIST_THRESH))
                    zone_meta[pid] = (frame2, roi, x_off, zw, h2)

            # --- CASE B: SINGLE HIGH-SPEED CAMERA ---
            else:
                h, w = frame1.shape[:2]
                if single_cam_4p:
                    step = w // 4
                    z = {
                        "P1": (frame1[:, 0:step], 0, step),
                        "P2": (frame1[:, step:step*2], step, step),
                        "P3": (frame1[:, step*2:step*3], step*2, step),
                        "P4": (frame1[:, step*3:w], step*3, w - step*3),
                    }
                else:
                    mid_x = w // 2
                    z = {
                        "P1": (frame1[:, :mid_x], 0, mid_x),
                        "P2": (frame1[:, mid_x:], mid_x, w - mid_x),
                    }
                for pid, (roi, x_off, zw) in z.items():
                    futures.append(thread_pool.submit(infer_player_zone, roi, pid, trackers[pid], timestamp_ms, RECEIVE_DIST_THRESH))
                    zone_meta[pid] = (frame1, roi, x_off, zw, h)

            # Collect results in parallel
            payload = {}
            for f in futures:
                pid, final_state, raw_state, wrist_dist, landmarks = f.result()
                payload[pid] = final_state
                frame, roi, x_off, zw, zh = zone_meta[pid]
                render_player_zone(frame, roi, pid, final_state, raw_state, wrist_dist, landmarks, x_off, zw, zh, RECEIVE_DIST_THRESH)

            # Broadcast UDP packet to Godot
            sock.sendto(json.dumps(payload).encode("utf-8"), (args.ip, args.port))

            if payload != last_printed_payload:
                print(f"[UDP SENT] {json.dumps(payload)}", flush=True)
                last_printed_payload = payload.copy()

            # Prepare Display
            if use_two_cams:
                cv2.putText(frame1, "TEAM BLUE (P1 & P2)", (14, h1 - 14), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (255, 200, 50), 2, cv2.LINE_AA)
                cv2.putText(frame2, "TEAM RED (P3 & P4)", (14, h2 - 14), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (50, 80, 255), 2, cv2.LINE_AA)
                target_h = max(h1, h2)
                f1_d = cv2.resize(frame1, (int(w1 * target_h / h1), target_h)) if h1 != target_h else frame1
                f2_d = cv2.resize(frame2, (int(w2 * target_h / h2), target_h)) if h2 != target_h else frame2
                display_frame = cv2.hconcat([f1_d, f2_d])
            else:
                tag = "4P (SINGLE CAM SPLIT)" if single_cam_4p else "TEAM BLUE (P1 & P2 vs BOTS)"
                cv2.putText(frame1, tag, (14, frame1.shape[0] - 14), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (255, 200, 50), 2, cv2.LINE_AA)
                display_frame = frame1

            now = time.time()
            fps = 1.0 / max(now - prev_time, 1e-5)
            prev_time = now

            dh, dw = display_frame.shape[:2]
            mode_tag = "2 Cams (4P)" if use_two_cams else ("1 Cam (4P)" if single_cam_4p else "1 Cam (vs Bots)")
            cv2.putText(
                display_frame, f"FPS: {int(fps)} | {mode_tag}", (dw - 220, dh - 14),
                cv2.FONT_HERSHEY_SIMPLEX, 0.55, (0, 255, 0), 2, cv2.LINE_AA
            )

            if gui_available:
                try:
                    cv2.imshow(window_title, display_frame)
                    key = cv2.waitKey(1) & 0xFF
                    if key in (ord("q"), 27):
                        break
                    elif key == ord("m"):
                        mirror_mode = not mirror_mode
                    elif key in (ord("+"), ord("=")):
                        RECEIVE_DIST_THRESH = min(1.0, RECEIVE_DIST_THRESH + 0.05)
                        print(f"[INFO] RECEIVE_DIST_THRESH: {RECEIVE_DIST_THRESH:.2f}", flush=True)
                    elif key == ord("-"):
                        RECEIVE_DIST_THRESH = max(0.15, RECEIVE_DIST_THRESH - 0.05)
                        print(f"[INFO] RECEIVE_DIST_THRESH: {RECEIVE_DIST_THRESH:.2f}", flush=True)
                except Exception:
                    gui_available = False
            else:
                time.sleep(0.005)

    finally:
        print("[INFO] Releasing cameras and shutting down...", flush=True)
        thread_pool.shutdown(wait=False)
        for cam in opened_cams:
            cam.release()
        cv2.destroyAllWindows()
        for tracker in trackers.values():
            tracker.close()
        sock.close()
        print("[INFO] Clean shutdown complete.", flush=True)


if __name__ == "__main__":
    main()
