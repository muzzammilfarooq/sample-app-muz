from django.test import TestCase

from .models import Order


class HealthTests(TestCase):
    def test_health_returns_ok(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["status"], "ok")

    def test_health_rejects_post(self):
        self.assertEqual(self.client.post("/health").status_code, 405)


class OrdersTests(TestCase):
    def test_orders_reads_from_database(self):
        Order.objects.all().delete()  # drop the seed rows so the count is exact
        Order.objects.create(customer="alice", item="keyboard", quantity=2)

        response = self.client.get("/orders")

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body["count"], 1)
        self.assertEqual(body["orders"][0]["customer"], "alice")
        self.assertEqual(body["orders"][0]["quantity"], 2)
