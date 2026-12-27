/*
Практическая работа №3. TechStore — логическая витрина продаж.
Назначение: предоставить аналитический интерфейс к готовому TechStore_DWH
для отчётов о выручке, товарах, клиентах, заказах, месяцах и городах.
Запускать целиком в Microsoft SQL Server после ЛР2.
*/
SET NOCOUNT ON;
GO

/*
ЛР3 TechStore — контроль исходного состояния после ЛР2.
Скрипт ничего не изменяет.
*/

IF DB_ID(N'TechStore_DWH') IS NULL
    THROW 51000, N'База TechStore_DWH не найдена.', 1;
GO

USE TechStore_DWH;
GO

SELECT 'DimCustomer' AS ObjectName, COUNT(*) AS [RowCount], 15 AS ExpectedRows
FROM dbo.DimCustomer
UNION ALL
SELECT 'DimProduct', COUNT(*), 20 FROM dbo.DimProduct
UNION ALL
SELECT 'DimDate', COUNT(*), 25 FROM dbo.DimDate
UNION ALL
SELECT 'FactSales', COUNT(*), 53 FROM dbo.FactSales;
GO

SELECT
    SUM(Quantity) AS TotalUnits,
    CAST(SUM(Amount) AS DECIMAL(18,2)) AS TotalRevenue,
    62 AS ExpectedUnits,
    CAST(2279410.00 AS DECIMAL(18,2)) AS ExpectedRevenue
FROM dbo.FactSales;
GO

IF (SELECT COUNT(*) FROM dbo.DimCustomer) <> 15
   OR (SELECT COUNT(*) FROM dbo.DimProduct) <> 20
   OR (SELECT COUNT(*) FROM dbo.DimDate) <> 25
   OR (SELECT COUNT(*) FROM dbo.FactSales) <> 53
   OR (SELECT SUM(Quantity) FROM dbo.FactSales) <> 62
   OR (SELECT SUM(Amount) FROM dbo.FactSales) <> 2279410.00
BEGIN
    THROW 51001, N'Исходное состояние не совпадает с финалом ЛР2. Сначала восстановить ЛР2.', 1;
END;
GO

SELECT N'READY_FOR_LAB03' AS Status;
GO


-- Sales Data Mart предназначена для анализа продаж по времени, категории,
-- товару, клиенту и городу. Источник — готовое DWH; агрегаты вычисляются при SELECT.
USE TechStore_DWH;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF SCHEMA_ID(N'mart') IS NULL
    EXEC(N'CREATE SCHEMA mart AUTHORIZATION dbo');
GO

-- Вопрос: какая выручка получена по категориям за каждый месяц?
-- Grain: одна строка = год + месяц + категория.
-- Measures: уникальные заказы, проданные единицы, выручка, выручка на заказ.
-- Dimensions: год и месяц (DimDate), категория (DimProduct).
CREATE OR ALTER VIEW mart.vw_SalesByMonthCategory
AS
SELECT
    d.[Year],
    d.[Month] AS MonthNumber,
    d.MonthName,
    p.Category,
    COUNT(DISTINCT f.OrderID) AS OrdersCount,
    SUM(f.Quantity) AS UnitsSold,
    CAST(SUM(f.Amount) AS decimal(18, 2)) AS Revenue,
    CAST(SUM(f.Amount) / NULLIF(COUNT(DISTINCT f.OrderID), 0)
         AS decimal(18, 2)) AS AvgRevenuePerOrder
FROM dbo.FactSales AS f
JOIN dbo.DimDate AS d ON d.DateKey = f.DateKey
JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
GROUP BY d.[Year], d.[Month], d.MonthName, p.Category;
GO

-- Вопрос: какие товары приносят больше всего выручки?
-- Grain: одна строка = товар.
-- Measures: уникальные заказы, проданные единицы, выручка, историческая цена единицы.
-- Dimensions: идентификатор, название и категория товара (DimProduct).
CREATE OR ALTER VIEW mart.vw_ProductPerformance
AS
SELECT
    p.ProductID,
    p.ProductName,
    p.Category,
    COUNT(DISTINCT f.OrderID) AS OrdersCount,
    SUM(f.Quantity) AS UnitsSold,
    CAST(SUM(f.Amount) AS decimal(18, 2)) AS Revenue,
    CAST(SUM(f.Amount) / NULLIF(SUM(f.Quantity), 0)
         AS decimal(18, 2)) AS AvgHistoricalUnitPrice
FROM dbo.FactSales AS f
JOIN dbo.DimProduct AS p ON p.ProductKey = f.ProductKey
GROUP BY p.ProductID, p.ProductName, p.Category;
GO

-- Вопрос: какие клиенты обеспечивают наибольший оборот и средний чек?
-- Grain: одна строка = клиент.
-- Measures: уникальные заказы, приобретённые единицы, расходы, средний чек.
-- Dimensions: идентификатор, имя, фамилия и город клиента (DimCustomer).
CREATE OR ALTER VIEW mart.vw_CustomerValue
AS
SELECT
    c.CustomerID,
    c.FirstName,
    c.LastName,
    c.City,
    COUNT(DISTINCT f.OrderID) AS OrdersCount,
    SUM(f.Quantity) AS UnitsPurchased,
    CAST(SUM(f.Amount) AS decimal(18, 2)) AS TotalSpent,
    CAST(SUM(f.Amount) / NULLIF(COUNT(DISTINCT f.OrderID), 0)
         AS decimal(18, 2)) AS AvgOrderValue
FROM dbo.FactSales AS f
JOIN dbo.DimCustomer AS c ON c.CustomerKey = f.CustomerKey
GROUP BY c.CustomerID, c.FirstName, c.LastName, c.City;
GO

-- Вопрос: какие города лидируют по выручке и числу покупателей?
-- Grain: одна строка = город клиента.
-- Measures: уникальные клиенты и заказы, проданные единицы, выручка, средний чек.
-- Dimensions: город (DimCustomer).
CREATE OR ALTER VIEW mart.vw_SalesByCity
AS
SELECT
    c.City,
    COUNT(DISTINCT c.CustomerID) AS CustomersCount,
    COUNT(DISTINCT f.OrderID) AS OrdersCount,
    SUM(f.Quantity) AS UnitsSold,
    CAST(SUM(f.Amount) AS decimal(18, 2)) AS Revenue,
    CAST(SUM(f.Amount) / NULLIF(COUNT(DISTINCT f.OrderID), 0)
         AS decimal(18, 2)) AS AvgOrderValue
FROM dbo.FactSales AS f
JOIN dbo.DimCustomer AS c ON c.CustomerKey = f.CustomerKey
GROUP BY c.City;
GO

-- Системный каталог: обязательные представления и структура первой витрины.
SELECT
    s.name AS SchemaName,
    v.name AS ViewName
FROM sys.views AS v
JOIN sys.schemas AS s ON s.schema_id = v.schema_id
WHERE s.name = N'mart'
  AND v.name IN (N'vw_SalesByMonthCategory', N'vw_ProductPerformance',
                 N'vw_CustomerValue', N'vw_SalesByCity')
ORDER BY v.name;
GO

SELECT
    c.column_id AS ColumnId,
    c.name AS ColumnName,
    t.name AS DataType,
    c.max_length AS MaxLength,
    c.precision AS [Precision],
    c.scale AS Scale
FROM sys.columns AS c
JOIN sys.types AS t ON t.user_type_id = c.user_type_id
WHERE c.object_id = OBJECT_ID(N'mart.vw_SalesByMonthCategory')
ORDER BY c.column_id;
GO

-- 7.1. TOP 5 товаров по выручке.
SELECT TOP (5)
    ProductID, ProductName, Category, OrdersCount, UnitsSold, Revenue,
    AvgHistoricalUnitPrice
FROM mart.vw_ProductPerformance
ORDER BY Revenue DESC, ProductID;
GO

-- 7.2. TOP 3 клиентов по расходам.
SELECT TOP (3)
    CustomerID, FirstName, LastName, City, OrdersCount,
    UnitsPurchased, TotalSpent, AvgOrderValue
FROM mart.vw_CustomerValue
ORDER BY TotalSpent DESC, CustomerID;
GO

-- 7.3. Город-лидер по выручке.
SELECT TOP (1)
    City, CustomersCount, OrdersCount, UnitsSold, Revenue, AvgOrderValue
FROM mart.vw_SalesByCity
ORDER BY Revenue DESC, City;
GO

-- 7.4. Год, месяц и категория с максимальной выручкой.
SELECT TOP (1)
    [Year], MonthNumber, MonthName, Category, OrdersCount,
    UnitsSold, Revenue, AvgRevenuePerOrder
FROM mart.vw_SalesByMonthCategory
ORDER BY Revenue DESC, [Year], MonthNumber, Category;
GO

/*
ЛР3 — итоговые проверки.
Скрипт рассчитан на обязательные имена VIEW из задания.
*/

USE TechStore_DWH;
GO

-- 1. Обязательные VIEW.
SELECT
    s.name AS SchemaName,
    v.name AS ViewName
FROM sys.views AS v
JOIN sys.schemas AS s
    ON s.schema_id = v.schema_id
WHERE s.name = N'mart'
  AND v.name IN (
      N'vw_SalesByMonthCategory',
      N'vw_ProductPerformance',
      N'vw_CustomerValue',
      N'vw_SalesByCity'
  )
ORDER BY v.name;
GO

-- 2. Row count и сверка аддитивных итогов.
SELECT
    N'mart.vw_SalesByMonthCategory' AS ObjectName,
    COUNT(*) AS [RowCount],
    SUM(UnitsSold) AS TotalUnits,
    CAST(SUM(Revenue) AS DECIMAL(18,2)) AS TotalRevenue
FROM mart.vw_SalesByMonthCategory
UNION ALL
SELECT
    N'mart.vw_ProductPerformance',
    COUNT(*),
    SUM(UnitsSold),
    CAST(SUM(Revenue) AS DECIMAL(18,2))
FROM mart.vw_ProductPerformance
UNION ALL
SELECT
    N'mart.vw_CustomerValue',
    COUNT(*),
    SUM(UnitsPurchased),
    CAST(SUM(TotalSpent) AS DECIMAL(18,2))
FROM mart.vw_CustomerValue
UNION ALL
SELECT
    N'mart.vw_SalesByCity',
    COUNT(*),
    SUM(UnitsSold),
    CAST(SUM(Revenue) AS DECIMAL(18,2))
FROM mart.vw_SalesByCity;
GO

-- 3. Контрольные лидеры.
WITH BestMonthCategory AS (
    SELECT TOP (1)
        CONCAT([Year], N'-', RIGHT(N'0' + CAST(MonthNumber AS NVARCHAR(2)), 2),
               N' / ', Category) AS Leader,
        UnitsSold AS UnitsValue,
        Revenue
    FROM mart.vw_SalesByMonthCategory
    ORDER BY Revenue DESC, [Year], MonthNumber, Category
),
BestProduct AS (
    SELECT TOP (1)
        ProductName AS Leader,
        UnitsSold AS UnitsValue,
        Revenue
    FROM mart.vw_ProductPerformance
    ORDER BY Revenue DESC, ProductName
),
BestCustomer AS (
    SELECT TOP (1)
        CONCAT(FirstName, N' ', LastName) AS Leader,
        OrdersCount AS UnitsValue,
        TotalSpent AS Revenue
    FROM mart.vw_CustomerValue
    ORDER BY TotalSpent DESC, LastName, FirstName
),
BestCity AS (
    SELECT TOP (1)
        City AS Leader,
        OrdersCount AS UnitsValue,
        Revenue
    FROM mart.vw_SalesByCity
    ORDER BY Revenue DESC, City
)
SELECT N'MonthCategory' AS CheckName, Leader, UnitsValue, CAST(Revenue AS DECIMAL(18,2)) AS Revenue
FROM BestMonthCategory
UNION ALL
SELECT N'Product', Leader, UnitsValue, CAST(Revenue AS DECIMAL(18,2))
FROM BestProduct
UNION ALL
SELECT N'Customer', Leader, UnitsValue, CAST(Revenue AS DECIMAL(18,2))
FROM BestCustomer
UNION ALL
SELECT N'City', Leader, UnitsValue, CAST(Revenue AS DECIMAL(18,2))
FROM BestCity;
GO

-- 4. Структура одного VIEW через системные представления.
SELECT
    c.column_id AS ColumnId,
    c.name AS ColumnName,
    t.name AS DataType,
    c.max_length AS MaxLength,
    c.precision AS [Precision],
    c.scale AS Scale
FROM sys.columns AS c
JOIN sys.types AS t
    ON t.user_type_id = c.user_type_id
WHERE c.object_id = OBJECT_ID(N'mart.vw_SalesByMonthCategory')
ORDER BY c.column_id;
GO

-- Ожидаемые ключевые значения:
-- VIEW = 4
-- vw_SalesByMonthCategory: 40 строк, 62 units, 2279410.00 revenue
-- vw_ProductPerformance:    20 строк, 62 units, 2279410.00 revenue
-- vw_CustomerValue:         15 строк, 62 units, 2279410.00 total spent
-- vw_SalesByCity:           10 строк, 62 units, 2279410.00 revenue
--
-- Лидеры:
-- MonthCategory: 2026-03 / Ноутбуки, 3 units, 300000.00
-- Product: Ноутбук Pro 14, 6 units, 720000.00
-- Customer: Иван Иванов, 3 orders, 368000.00
-- City: Москва, 7 orders, 775000.00

