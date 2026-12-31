# 📊 Data Preprocessing — Seminar 1 (Summary)

Ниже теория закреплена на примерах из датасета `mpg`.

## 🔹 Общая идея
Перед обучением модели данные нужно подготовить:

1. Понять структуру
2. Найти проблемы
3. Исправить их
4. Привести данные к удобному виду для ML

---

# 🔹 1. Первичный анализ данных

## Основные команды

```python
df.shape        # размер таблицы
df.head()       # первые строки
df.info()       # структура
df.describe()   # статистика
```

## Что важно понять

- сколько строк и столбцов
- какие типы данных
- есть ли пропуски

## Пример из `mpg`

```python
df = sns.load_dataset('mpg')
print(df.shape)
print(df.head())
print(df.info())
```

Что видно по датасету:
- около 398 строк и 9 столбцов
- есть числовые и текстовые признаки
- `origin` и `name` — текстовые признаки

---

# 🔹 2. Пропуски (Missing Values)

## Поиск

```python
df.isna().sum()
```

## Почему важно

Модели НЕ умеют работать с NaN.

## Пример из `mpg`

```python
print(df.isna().sum())
```

Что видно:
- пропуски есть в `horsepower`
- в остальных столбцах пропусков нет

## Способы обработки

| Метод | Когда использовать |
|------|------------------|
| удалить строки | мало данных → плохо |
| mean | нет выбросов |
| median | есть выбросы |

## Вывод

👉 Лучше использовать медиану, если есть разброс.

## Пример заполнения

```python
from sklearn.impute import SimpleImputer

imputer = SimpleImputer(strategy='median')
df['horsepower'] = imputer.fit_transform(df[['horsepower']])
```

Смысл:
- считаем медиану по `horsepower`
- подставляем её вместо `NaN`

---

# 🔹 3. Дубликаты

## Проверка

```python
df.duplicated().sum()
```

## Пример из `mpg`

```python
print(df.duplicated().sum())
```

В этом датасете полностью дублирующихся строк обычно нет.

## Удаление

```python
df = df.drop_duplicates()
```

## Почему важно

Дубликаты могут:
- исказить статистику
- “обмануть” модель

---

# 🔹 4. Выбросы (Outliers)

## Что это

Экстремальные значения, которые сильно отличаются от остальных.

---

## 📦 Метод IQR

## Пример из `mpg`

```python
Q1 = df['horsepower'].quantile(0.25)
Q3 = df['horsepower'].quantile(0.75)
IQR = Q3 - Q1

lower = Q1 - 1.5 * IQR
upper = Q3 + 1.5 * IQR

outliers = df[(df['horsepower'] < lower) | (df['horsepower'] > upper)]
print(len(outliers))
```

Смысл на примере `horsepower`:
- находим центральную часть распределения
- всё, что сильно выше или ниже, считаем выбросами

### Формула

```python
IQR = Q3 - Q1
```

### Границы

```python
lower = Q1 - 1.5 * IQR
upper = Q3 + 1.5 * IQR
```

### Смысл

- внутри → нормальные значения
- снаружи → выбросы

---

## 📈 Метод Z-score

### Формула

```text
Z = (x - mean) / std
```

### Интерпретация

| Z | значение |
|--|--------|
| 0 | среднее |
| 1 | нормально |
| >3 | выброс |

---

## 🔥 Разница

| Метод | Особенность |
|------|------------|
| IQR | устойчив |
| Z-score | чувствителен |

---

## Обработка

```python
df['col'] = df['col'].clip(lower, upper)
```

👉 обрезаем выбросы, не удаляя строки

## Пример из `mpg`

```python
df['horsepower'] = df['horsepower'].clip(lower, upper)
```

То есть:
- слишком маленькие значения поднимаются до `lower`
- слишком большие опускаются до `upper`

---

# 🔹 5. Стандартизация

## Зачем

Привести данные к одному масштабу.

---

## Формула

```text
(x - mean) / std
```

---

## Код

```python
from sklearn.preprocessing import StandardScaler

scaler = StandardScaler()
scaled = scaler.fit_transform(df[numeric_cols])
```

## Пример из `mpg`

```python
numeric_cols = ['mpg', 'displacement', 'horsepower', 'weight', 'acceleration']
scaler = StandardScaler()
scaled = scaler.fit_transform(df[numeric_cols])
mpg_scaled = pd.DataFrame(scaled, columns=numeric_cols)

print(mpg_scaled.mean())
print(mpg_scaled.std())
```

После стандартизации:
- среднее по каждому столбцу ≈ 0
- стандартное отклонение ≈ 1

---

## Результат

```text
mean ≈ 0
std ≈ 1
```

---

# 🔹 6. Кодирование категорий

## Проблема

Модель не понимает текст.

---

## One-Hot Encoding

```python
from sklearn.preprocessing import OneHotEncoder

encoder = OneHotEncoder(drop='first')
encoded = encoder.fit_transform(df[['origin']])
```

## Пример из `mpg`

```python
print(df['origin'].value_counts())

encoder = OneHotEncoder(drop='first', sparse_output=False)
encoded = encoder.fit_transform(df[['origin']])
encoded_cols = encoder.get_feature_names_out(['origin'])
origin_df = pd.DataFrame(encoded, columns=encoded_cols, index=mpg_scaled.index)

mpg_scaled = pd.concat([mpg_scaled, origin_df], axis=1)
print(mpg_scaled.head())
```

Что важно:
- у `origin` три категории: `usa`, `japan`, `europe`
- после `drop='first'` одна категория исчезает и становится базовой
- поэтому отсутствие, например, `origin_europe` — это нормально

---

## Почему drop='first'

Избегаем избыточности признаков.

---

## Альтернатива

```python
pd.get_dummies(df['origin'], drop_first=True)
```

---

# 🔹 7. Сохранение

```python
df.to_csv("file.csv", index=False)
```

## Пример из `mpg`

```python
mpg_scaled.to_csv('mpg_processed.csv', index=False)

check_df = pd.read_csv('mpg_processed.csv')
print(check_df.shape)
```

Смысл:
- сохраняем итоговую обработанную таблицу
- потом читаем обратно
- проверяем, что размерность совпадает

---

# 🔥 Главный вывод

```text
ML = 70% подготовка данных
```

---

# 🔥 Pipeline

```text
данные → очистка → анализ → преобразование → модель
```

---

# 🔥 Что ты теперь умеешь

- находить пропуски
- работать с выбросами
- понимать статистику
- масштабировать данные
- кодировать категории

---

# 🔥 Ключевые идеи

- mean и std чувствительны к выбросам
- медиана и IQR устойчивы
- масштаб важен для моделей
- текст нужно кодировать

---

# 🚀 Итог

Ты прошёл полный цикл подготовки данных для машинного обучения.

