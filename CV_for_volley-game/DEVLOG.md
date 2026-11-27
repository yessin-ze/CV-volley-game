## using computer vision as control for a party video game ##
ok this project  is inspired by one of my favorite childhood game for ps2 clalled (EyeToy: Play) 2003
where the player uses the ps2 camera to play various mini games , while the original does not use 
computer-vision by our modern definition , i want to do something simulair using modern technologie


I am building a fast-paced **2D 4-Player (2v2) Arcade Volleyball Party Game** for a university booth 
challenge  , this project focuses on  Building the Computer Vision (CV) input system** in Python to 
replace keyboard buttons with real-time body pose detection, and connecting it to Godot via **UDP 
sockets**. 
-----------------------------------------------------------------------------------------------------------------------
step 0 : planing 
-----------------------------------------------------------------------------------------------------------------------
this project will have multiple phases sush as 
Phase 1: Python Environment & Camera Hardware Calibration
phase 2 : Pose Detection & Heuristic Calibration (cv_controller.py Core)
Phase 3: Booth Visual Overlay & UDP Broadcaster
Godot 4 UDP Receiver & Hybrid Input Integration (UDPController.gd)
Phase 5: One-Click Booth Launcher & Packaging
-----------------------------------------------------------------------------------------------------------------------
step 1 : setting up the envirement 
-----------------------------------------------------------------------------------------------------------------------
we are going to use these main libraries we will be using : 
opencv-python ; Pulls raw video frames from your Linux webcam and split it in 2 (a half for each player )
mediapipe : Takes an image crop from OpenCV and locates 33 specific 3D body joints (landmarks) in under 15 milliseconds on a standard CPU 
perfect for our use case
 https://www.researchgate.net/figure/Pose-landmarks-in-MediaPipe-Pose-Landmark-Model_fig1_369058814
numpyOpenCV represents every video frame as a 3D NumPy matrix of pixels (Height × Width × Color). When we split the screen in half with frame
[:, :mid_x], that is actually a zero-copy NumPy array slice—meaning splitting the camera for 2 players takes 0 milliseconds of extra CPU time.
-----------------------------------------------------------------------------------------------------------------------
step 2 : How Our Implementation Pipeline Works (Frame by Frame)
-----------------------------------------------------------------------------------------------------------------------
this is the hardest step , here what the code does  :  
1.first we will spit the 640×480 frame from the webcam and mirrors it horizontally (cv2.flip) then we split it in the middle using numpy (x=360)
2.For each player's half-screen, MediaPipe outputs normalized (x, y) coordinates ranging from 0.0 to 1.0 traking down the joint 
3.as much as i want to use machine learning and train a classifier for each move(block , recive , SPIKE! , neutral) its simply not practicle and will cause more problems then it 
solve sush as input delay ruining the players experience .instead we will  compare joint location directly 
    Body-Size Normalization: First, we measure torso_height = abs(hip.y - shoulder.y). Whether a visitor stands close to the webcam or far back, or is tall or short, dividing distances by torso_height keeps the trigger zones consistent.
    SPIKE check: Is one wrist significantly higher than the nose (wrist.y < nose.y) while the other wrist is down below the chest (wrist.y > shoulder.y)?
    BLOCK check: Are both wrists raised above the nose (l_wrist.y < nose.y and r_wrist.y < nose.y) OR clasped together low in a bump stance?
    recive  check: wrist_distance < 0.45 * torso_height AND both wrists below chest level (wrist.y > mid_shoulder_y + 0.3 * torso_height)
-----------------------------------------------------------------------------------------------------------------------
step 3 : Phase 3: Booth Visual Overlay & UDP Broadcaster
-----------------------------------------------------------------------------------------------------------------------
we made a simple Booth Visual Overlay for now : bleu for recive , red for SPIKE , and orange for pass 
i am planing to make it more visually apealing for the real booth , for our little prototype / proof
of concept this shall sufice 
-----------------------------------------------------------------------------------------------------------------------
step 4 : Godot 4 UDP Receiver
-----------------------------------------------------------------------------------------------------------------------
we created a 2Dnode in godot with the sole perpuse to listen for the  udp package's comming from 
our python script then set the state acordingly to those package's
