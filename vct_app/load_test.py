import time
import urllib.request
import json
from concurrent.futures import ThreadPoolExecutor, as_completed

BASE_URL = "http://127.0.0.1:8000"
USERS = 50         # кількість одночасних потоків (користувачів)
TOTAL_REQ = 500    # загальна кількість запитів

def send_request(i):
    start = time.perf_counter()
    try:
        if i % 3 == 0:
            # GET /api/summary
            req = urllib.request.Request(f"{BASE_URL}/api/summary")
        elif i % 3 == 1:
            # GET /api/options
            req = urllib.request.Request(f"{BASE_URL}/api/options")
        else:
            # POST /api/rag
            data = json.dumps({"query": "Abyss Sentinels", "top_k": 3}).encode("utf-8")
            req = urllib.request.Request(
                f"{BASE_URL}/api/rag",
                data=data,
                headers={"Content-Type": "application/json"},
                method="POST",
            )
        with urllib.request.urlopen(req, timeout=10) as resp:
            ok = resp.status == 200
    except Exception:
        ok = False
    elapsed = time.perf_counter() - start
    return ok, elapsed

times = []
success = 0
t0 = time.perf_counter()

with ThreadPoolExecutor(max_workers=USERS) as executor:
    futures = [executor.submit(send_request, i) for i in range(TOTAL_REQ)]
    for f in as_completed(futures):
        ok, elapsed = f.result()
        times.append(elapsed)
        if ok:
            success += 1

total_time = time.perf_counter() - t0
print(f"Всього запитів: {TOTAL_REQ}")
print(f"Одночасних користувачів: {USERS}")
print(f"Загальна тривалість тесту: {total_time:.2f} с")
print(f"Середній час відповіді: {sum(times)/len(times):.3f} с")
print(f"Максимальний час відповіді: {max(times):.3f} с")
print(f"Успішні транзакції: {success/TOTAL_REQ*100:.2f} %")
print(f"Помилкові транзакції: {(TOTAL_REQ-success)/TOTAL_REQ*100:.2f} %")