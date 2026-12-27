**English** | [Türkçe](../rehber/1-malzemeler-ve-guvenlik.md)

# 1. Parts and safety

## Parts

| What | How many | Note |
|---|---|---|
| ESP32-S3 development board | 1 | DevKitC-1 layout, with the pins already soldered. A classic ESP32 will not do: GPIO 6-11 cannot be used on it |
| 1K resistor | 2 | All resistors 1/4 W |
| 100 Ω resistor | 1 | |
| 22K resistor | 4 | |
| 4.7K resistor | 2 | |
| 100K resistor | 1 | |
| Female-female jumper wire | 8 | One end is cut off and soldered, the female end plugs into the ESP32 |
| Heat-shrink tube or tape | some | |
| USB cable and a power bank or a 5 V phone charger | 1 | For the first setup. The charger must have a two-pin (unearthed) plug |

Later the ESP32 can be powered from a wall socket or from the intercom's own 24 V line. The second one needs a few more parts, listed in [chapter 9](9-permanent-power.md). Look now if you want to order everything at once.

Tools: a soldering iron with a fine tip, thin solder, a multimeter. A holder that keeps the board still makes soldering much easier.

You also need a computer at home that is always on (Raspberry Pi, mini PC, NAS): the server runs there.

Colour codes (four bands):

| Value | Bands |
|---|---|
| 100 Ω | brown, black, brown |
| 1K | brown, black, red |
| 4.7K | yellow, violet, red |
| 22K | red, red, orange |
| 100K | brown, black, yellow |

Five-band resistors use a different order, measuring them with a multimeter is the easiest way.

## Three rules

1. **While soldering, the intercom is off its wall socket and the ESP32 is off its power.** Both.
2. **Never plug the ESP32 into a computer while it is wired to the intercom and the intercom is on the wall.** Use a power bank or a phone charger with a two-pin plug. A computer ties your home's earth to the building's line.
3. **Never let pins 1 to 8 of the socket touch each other.** They are the building's shared line. The basic setup touches only pin 7 (grey), and that through two 22K resistors. If you power it from the intercom's line, pins 1 and 4 are added, through a fuse and a resistor.

The voltages are low (24 V at most) and will not shock you. The iron does burn: keep it in its stand, and hold a burn under cool water for 20 minutes.

## Opening the intercom

1. Take the unit off its wall bracket and pull out the 10-pin socket at the back.
2. Undo the screws of the back cover and lift it slowly. The speaker is attached to the cover, its blue and red wires go to the board: do not tear them.
3. Turn the board so that **the buttons are at the top**. Every picture in this guide is shown that way.
4. Check that the board says **A513_R8**. If it says something else, do not trust the points in the pictures, measure first.

Next: [Server](2-server.md)
