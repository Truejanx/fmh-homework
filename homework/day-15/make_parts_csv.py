"""Day 15 - generate a fake ERP export of 2,000 parts -> erp_parts.csv

Columns match the fmh_part table: ErpPartNumber (alternate key 1), Name, Vendor + VendorSku (alternate key 2).
Deterministic (seeded), so running it again gives the same file and the second load is all updates.
"""
import csv
import random
from pathlib import Path

random.seed(15)
VENDORS = ["Grainger", "Fastenal", "Ferguson", "Johnstone Supply", "MSC Industrial", "HD Supply", "Carrier Parts", "Trane Supply"]
ITEMS = ["Air Filter", "V-Belt", "Bearing", "Contactor", "Capacitor", "Thermostat", "Ballast", "LED Tube", "Gasket",
         "Pump Seal", "Valve Actuator", "Pressure Switch", "Fuse", "Relay", "Motor", "Fan Blade", "Flush Valve", "Cartridge"]
SIZES = ["S", "M", "L", "XL", "10A", "20A", "1/2in", "3/4in", "1in", "24x24", "20x25"]

out = Path(__file__).with_name("erp_parts.csv")
skus_used = set()
with out.open("w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["ErpPartNumber", "Name", "Vendor", "VendorSku"])
    for i in range(2000):
        vendor = VENDORS[i % len(VENDORS)]
        while True:  # Vendor + VendorSku must be unique, or the second alternate key's index fails
            sku = f"{vendor[:3].upper()}-{random.randint(100000, 999999)}"
            if (vendor, sku) not in skus_used:
                skus_used.add((vendor, sku))
                break
        w.writerow([f"P-{10000 + i}", f"{random.choice(ITEMS)} {random.choice(SIZES)}", vendor, sku])
print(f"Wrote 2,000 parts to {out}")
