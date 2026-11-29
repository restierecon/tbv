def invoice_total(items, coupon):
    total = 0
    for item in items:
        price = item["price"] * item["qty"]
        if item.get("taxable"):
            price = price * 1.2
        total += price
    if coupon and total > coupon["min"]:
        total -= coupon["off"]
    return round(total, 2)
