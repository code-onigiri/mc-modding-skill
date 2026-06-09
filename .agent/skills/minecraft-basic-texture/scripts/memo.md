# Base

## 色

0:none
A:#000000
B:#555555
C:#c6c6c6
D:#ffffff
E:#373737
F:#8b8b8b

# Background (Vanilla)

バニラでよく見られるのサイズは176\*166です

中央はCで塗りつぶし

## 右下の角

```
[
    [B,B,B,A],
    [B,B,B,A],
    [B,B,A,0],
    [A,A,0,0]
]
```

## 左下の角

```
[
    [A,D,D,C],
    [0,A,C,B],
    [0,0,A,B],
    [0,0,0,A]
]
```

## 右上の角

```
[
    [A,0,0,0],
    [D,A,0,0],
    [D,C,A,0],
    [C,B,B,A]
]
```

## 左上の角

```
[
    [0,0,A,A],
    [0,A,D,D],
    [A,D,D,D],
    [A,D,D,D]
]
```

## 右サイド

サイドは延長して使います

```
[A,D,D,C]
```

## 左サイド

```
[C,B,B,A]
```

## 上サイド

```
[
    [A],
    [D],
    [D],
    [C]
]
```

## 下サイド

```
[
    [C],
    [B],
    [B],
    [A]
]
```

# ItemSlot (Vanilla)

## 全体(18\*18)

```
[
    [E,E,E,E,E,E,E,E,E,E,E,E,E,E,E,E,E,F],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [E,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,F,D],
    [F,D,D,D,D,D,D,D,D,D,D,D,D,D,D,D,D,D]
]
```

# Inventory (Vanilla)

これは前述のItemSlotを9\*4に並べたものです
まずItemSlotを隙間なしで横9列縦三列に並べます
そして下に四ピクセル開けてさらに下にItemSlotを横9列縦一列並べたら完成です。

# Widget (Vanilla)

ウィジェットは公式のsprites/widgetの中にあるものを流用したらいい
サイズには注意すること
