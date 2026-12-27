**English** | [Türkçe](../rehber/4-kablolar.md)

# 4. Wiring, step by step

The intercom is **off the wall** and the ESP32 is **off its power**. We look at the board from the back, **buttons at the top**.

![All wires](images/wiring.svg)

| Wire | On the intercom board | In between | On the ESP32 |
|---|---|---|---|
| **1** | Talk button, top point | nothing | GND |
| **2** | Talk button, bottom point | 1K and 100 Ω in parallel | GPIO 5 |
| **3** | Key button, bottom point | 1K | GPIO 6 |
| **4** | Pin 7 of the socket (grey) | 22K + 22K, then 4.7K to GND | GPIO 7 |
| **5** | Speaker plug, in line with the blue wire | 22K + 22K, then 4.7K to GND | GPIO 8 |
| **6** | The 2.4 V point of the microphone | 100K | GPIO 9 |

![Where they are on the board](images/board.jpg)

## Step 1: Join the resistors on the table

![Joining the resistors](images/resistors.svg)

The part with the most wires is the divider. In order:

![Building the divider step by step](images/divider.svg)

1. Cut one end off the jumper wires and strip 5 mm. The female end stays on the ESP32 side.
2. **Wire 2:** put 1K and 100 Ω side by side, twist them together at both ends, solder.
3. **Wire 3:** a single 1K in line.
4. **Wires 4 and 5, make two:** the four steps above. Two 22Ks end to end; at the last end both the wire to the ESP32 and the 4.7K; at the other end of the 4.7K the GND wire.
5. **Wire 6:** a single 100K in line.
6. Cover every bare spot with heat-shrink tube.

**Check with the multimeter** (resistance range, before anything is connected):

| Wire | From where to where | What you should see |
|---|---|---|
| 2 | end to end | about 91 Ω |
| 3 | end to end | about 1 kΩ |
| 4, 5 | intercom end to GPIO end | about 44 kΩ |
| 4, 5 | GPIO end to GND end | about 4.7 kΩ |
| 6 | end to end | about 100 kΩ |

## Step 2: Buttons (wires 1, 2, 3)

First find which button belongs to which points on the back:

![Buttons on the front and solder points on the back](images/front-back.jpg)

Then solder the wires:

![Button wires](images/buttons.jpg)

1. Along the top edge the solder points of the buttons sit in groups of four. **The leftmost group is talk, the rightmost group is key** (next to the orange part).
2. The top row is GND, the bottom row is the signal.
3. Put a little solder on the end of the wire first, hold it on the point, touch it with the iron for 2-3 seconds, take the iron away.
4. Wire 1 → talk **top**. Wire 2 → talk **bottom**. Wire 3 → key **bottom**. The top point of the key button stays free.

> Do not use the 1K alone in wire 2. There is about 5K behind the talk pin: with 1K the voltage stays at 0.49 V, the button does not count as "fully pressed", and the intercom's speaker howls loudly while you talk from the phone. The 100 Ω fixed it.

## Step 3: Grey line (wire 4)

![Grey wire](images/grey-wire.jpg)

1. On the side of the white socket there are ten small pins. With the buttons at the top, **pin 1 is at the bottom** (red wire). Count from the bottom: **pin 7 is grey**.
2. Solder to that pin only, with very little solder. It must not run onto the neighbouring pins: if it does, take it off with solder wick.
3. Keep the 22K resistors **close to the board**. Then the line stays behind 44K even if the wire touches something one day.

## Step 4: Speaker (wire 5)

![Speaker wire](images/speaker.jpg)

1. Find the white plug marked `RING SP` on the board (a blue and a red wire go into it).
2. Of the two solder points behind the plug, use the one **in line with the blue wire**. The one in line with red is GND, there is no sound there.
3. Keep the iron off the white plastic, it melts. The plug stays in place.

## Step 5: Microphone (wire 6)

![Microphone wire](images/microphone.jpg)

One of the two points is the signal, the other is GND. **Do not solder before you have measured which is which:**

1. Plug the intercom into its wall socket (do not plug in the ESP32).
2. Multimeter on DC 20 V, black probe on the point of wire 1 (GND).
3. Touch points 1 and 2 in the picture with the red probe, one after the other. The one that shows **2.4 V** is the signal, the other shows 0 V.
4. Take the intercom off the wall and solder wire 6 to the 2.4 V point. The microphone is sensitive to heat, do not hold the iron there for more than 3 seconds.

Without a multimeter you can find it with the ESP32: [research/README.md](../research/README.md).

## Step 6: Plug into the ESP32

![ESP32 pins](images/esp32.svg)

1. Plug in the six wires and the GND ends of the two 4.7Ks. **Three GND pins** are used in total, you need the fourth one if you [power it from the intercom's line](9-permanent-power.md).
2. Look for solder bridges on the board with a magnifier or your phone's camera.
3. Tape the wires to the board so that a pull does not tear the solder.
4. Check that the speaker plug is in.

## Step 7: Power up and check

1. Plug the intercom into its **wall socket**.
2. Connect the ESP32 with a USB cable to **a power bank or a phone charger with a two-pin plug**. Not to a computer. Leave powering it from the intercom's line for later, first see it work like this.
3. Run this on your computer:

```sh
python tools/check.py
```

It presses no button, it only measures. On a sound installation it prints:

```
OK     intercom power         on
OK     5 talk button          3017 mV
OK     6 key button           3134 mV
OK     7 grey line            299 mV with pull-up
OK     8 speaker              287 mV with pull-up
OK     messages to the server 381 sent, 0 failed
```

Your numbers may differ a little. If a line says `CHECK`, what to do is written next to it. For 7 and 8, "OK" means the 4.7K is sound; whether the solder on the board holds shows at the first ring and the first time you listen.

Next: [First test](5-first-test.md)
