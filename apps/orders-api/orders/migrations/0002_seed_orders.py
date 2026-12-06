"""Seed a few rows so GET /orders shows something on a fresh database."""

from django.db import migrations

SEED = [
    ("alice", "keyboard", 1),
    ("bob", "monitor", 2),
    ("carol", "usb-c cable", 5),
]


def seed(apps, schema_editor):
    Order = apps.get_model("orders", "Order")
    for customer, item, quantity in SEED:
        Order.objects.create(customer=customer, item=item, quantity=quantity)


def unseed(apps, schema_editor):
    Order = apps.get_model("orders", "Order")
    Order.objects.filter(customer__in=[c for c, _, _ in SEED]).delete()


class Migration(migrations.Migration):
    dependencies = [("orders", "0001_initial")]

    operations = [migrations.RunPython(seed, unseed)]
