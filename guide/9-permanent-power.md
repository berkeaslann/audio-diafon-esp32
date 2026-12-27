**English** | [Türkçe](../rehber/9-kalici-besleme.md)

# 9. Permanent power

First get everything working with a power bank or a USB charger ([chapters 4](4-wiring.md) and [5](5-first-test.md)). Once you have seen it work, choose **one** of the two ways here.

| | A. From a wall socket | B. From the intercom's 24 V line |
|---|---|---|
| What it needs | A socket nearby | Soldering and a multimeter |
| Visible cable | A USB cable to the socket | None |
| Load on the building's line | None | A little |
| Risk | Next to none | Bad soldering can short the shared line |

**If there is a socket nearby, choose A.** B is for places without a socket near the intercom and for people who do not want to see a cable.

![Two ways to power it for good](images/power.svg)

## A. From a wall socket

1. Get an ordinary 5 V USB phone charger that gives at least 1 A and has a **two-pin (unearthed) plug**. Do not use an earthed charger or a computer: it ties the building's line to your home's earth.
2. Put the intercom on the wall, then connect the ESP32 to the charger with a USB cable.
3. Run `python tools/check.py`, every line should say `OK`.

If you hear a hum while listening, try another charger.

## B. From the intercom's 24 V line

The intercom's socket always carries 24 V (we measured 23.3 V). A step-down converter turns it into 5 V.

> **This line is shared by every flat.** Do not skip the fuse and the resistor: if something goes wrong, the fuse goes and not the line. We do not know how much load the line can carry. A single ESP32 caused no trouble for us; do not power anything else from it.

### Parts

| What | Note |
|---|---|
| 5 V step-down converter | Input at least 9-36 V, output **fixed 5 V**. We used an HW-272 with USB output |
| 500 mA glass fuse (5x20 mm) and an in-line holder | Protects the line |
| 10 Ω resistor, 1/4 W | Limits the current drawn at the first moment |
| 1N5819 diode | Protects the board against reversed wiring |
| Wire and heat-shrink tube | |

If you buy an adjustable converter, set its output to 5 V **before** you connect the ESP32. The HW-272 has a capacitor at its input; if yours does not, add a 100 µF 50 V capacitor there.

### 1. Prepare it on the table

The intercom is off the wall, there is no power anywhere.

1. **Red line**, end to end: wire, fuse holder, 10 Ω, diode. The **striped end of the diode faces the converter**. Cover the joints with heat-shrink tube. Do not put the fuse in yet.
2. Screw the end coming from the diode into the converter's `IN+`, and a separate black wire into `IN-`.
3. **5 V output:** you can plug the ESP32's USB cable into the converter's USB port, no soldering needed. If space is tight, solder two wires:

![The converter's 5 V output](images/power-converter.jpg)

### 2. Solder it to the intercom's socket

![The two pins that give 24 V](images/power-socket.jpg)

1. The free end of the red line goes to **pin 1**, the black wire to **pin 4**. Little solder, 2-3 seconds of iron at most.
2. The third pin is GND too, but **do not use it**: the second pin next to it is +24 V, and a solder bridge would short the line.

### 3. Measure without power

Multimeter on the diode (beeping) range, fuse in place, intercom still off the wall:

| From where to where | What you should see | If not |
|---|---|---|
| Pin 1, pin 4 | No beep | **Stop.** There is a solder bridge, do not put it on the wall before you have cleaned it |
| Pin 4, the ESP32's GND | Beep | The black wire's solder does not hold |
| Red probe on the intercom end of the red line, black probe on `IN+` | A number between 150 and 450 (190 for us) | If nothing changes, the fuse is not in, a joint does not hold, or the diode is the wrong way round |
| The converter's 5 V end, GND | No steady beep | The output is shorted, check the solder on the USB pins |

Pins 1 and 2 beep between each other, that is normal: both are +24 V.

### 4. Power up in this order

1. Put the intercom on the wall while the ESP32 is **not connected** to the converter.
2. Multimeter on DC 20 V, measure the converter's output: it should be **4.9-5.2 V** (5.03 V for us). This also shows you which end is plus and which is minus.
3. Take the intercom off the wall. Connect the converter's 5 V to the ESP32's `5V` pin (`5Vin` on some boards) and GND to the `GND` pin next to it (if you use a USB cable, just plug in the cable).
4. Put the intercom back. The ESP32's light turns on, and within half a minute the server's log says `ESP32 connected`.
5. Run `python tools/check.py`.

> **Never plug the USB of an ESP32 that is fed through its `5V` pin into a computer, a charger or a power bank.** That ties two supplies together. Upload the firmware over Wi-Fi (`sh tools/upload.sh`); if you must use USB, take the intercom off the wall and disconnect the `5V` wire first.

### Where it fits

The HW-272 and the fuse holder may be too thick for the hollow in the wall behind the unit. In that case put them below the unit, in cable trunking or a small box. Tape every part separately so that no metal touches.

## Either way

Keep `"notifyOffline": true` in `settings.json`: you are told when the ESP32 stops.

If you get stuck: [Troubleshooting](troubleshooting.md)
