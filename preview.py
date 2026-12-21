"""Create a quiet, synthetic 12-second audio fixture for the simulator."""
import math, wave, struct
with wave.open('Sources/Preview.wav', 'wb') as audio:
    audio.setparams((1, 2, 22050, 0, 'NONE', 'NONE'))
    for hz in [220, 277.18, 329.63, 415.3, 329.63, 277.18] * 2:
        audio.writeframes(b''.join(struct.pack('<h', int(2300 * math.sin(2*math.pi*hz*i/22050)
            * math.sin(math.pi*i/22050)**2)) for i in range(22050)))

# Kept outside Sources in the repository so a TestFlight build never ships it.
import shutil
shutil.copyfile('Preview/Clock.mp4','Sources/Clock.mp4')
