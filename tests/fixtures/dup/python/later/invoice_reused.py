from shop.cart import cart_total


def invoice_total(items, coupon):
    return cart_total(items, coupon)
