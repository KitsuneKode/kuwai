"""How much longer a check may take on a computer that is busy with other work, 1 to 4 times."""
import os


def patience():
    return min(4, max(1, os.getloadavg()[0] / (os.cpu_count() or 4)))
