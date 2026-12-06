from django.http import JsonResponse
from django.views.decorators.http import require_GET

from .models import Order


@require_GET
def health(request):
    # Liveness only: does not touch the database. If RDS has a blip we do not
    # want the ALB to kill every task (that would turn a DB issue into a full
    # outage and a restart storm). DB problems show up as 5xx on /orders.
    return JsonResponse({"status": "ok", "service": "orders-api"})


@require_GET
def list_orders(request):
    orders = list(Order.objects.values("id", "customer", "item", "quantity", "created_at")[:100])
    return JsonResponse({"count": len(orders), "orders": orders})
