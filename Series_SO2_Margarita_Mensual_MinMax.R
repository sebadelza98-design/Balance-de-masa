# =====================================================================
# SERIES DE TIEMPO SO2 - ESTACION MARGARITA (datos horarios 2023)
#   Figura 1  : Caso 7 (modelado) vs Observado
#   Figura 2  : Escenario 8 Calibrado (modelado) vs Observado
#   Figuras 3+: cada caso modelado y el Escenario 8 Calibrado, promedio mensual
#               y rango horario min-max
#   Excel     : % de horas sobre la norma primaria de 1 h, por caso
#
# Entrada : Consolidado_Modelacion_Casos.csv
#           (date, Caso_7_Modelado, ..., Caso_4_Modelado, SO2_obs_margarita, E_8_Calibrado)
# Salida  : <carpeta_series>/Serie_<estacion>_<contaminante>_<sufijo>.png
#           <carpeta_series>/Excedencias_SO2_Norma_Primaria_1h.xlsx
# =====================================================================

library(readr)
library(dplyr)
library(tidyr)
library(ggplot2)
library(openxlsx)

# =========================
# 1. PARAMETROS
# =========================

carpeta_proyecto <- "C:/Users/sebad/Desktop/Proyecto Chagres"
archivo_csv      <- file.path(carpeta_proyecto, "Consolidado_Modelacion_Casos.csv")  # editar si el CSV esta en otra carpeta
carpeta_series   <- carpeta_proyecto   # figuras y Excel se guardan aqui (sin subcarpetas)
res_png          <- 1000               # resolucion PNG (dpi)
col_esc8_nombre  <- "E_8_Calibrado"    # columna del Escenario 8 calibrado en el CSV

# =========================
# 2. LECTURA DEL CSV
# =========================

df <- read_csv(
  archivo_csv,
  col_types = cols(
    date = col_character(),
    .default = col_double()
  ),
  na = c("", "NA", "NaN")
)

names(df) <- trimws(names(df))   # sin espacios al inicio/fin en los encabezados

# El CSV mezcla formatos de fecha (d/m/aaaa H:MM y dd-mm-aaaa HH:MM),
# siempre en orden dia-mes-anio. Se unifican a POSIXct en UTC
# (UTC evita huecos/duplicados por cambio de hora de verano).
df <- df %>%
  mutate(
    date = as.POSIXct(
      gsub("/", "-", trimws(date), fixed = TRUE),
      format = "%d-%m-%Y %H:%M",
      tz = "UTC"
    )
  )

if (anyNA(df$date)) {
  stop(
    "Fechas no reconocidas en las filas: ",
    paste(head(which(is.na(df$date)), 10), collapse = ", ")
  )
}

df <- arrange(df, date)

if (anyDuplicated(df$date)) stop("Existen fechas horarias duplicadas.")

if (any(diff(as.numeric(df$date)) != 3600)) {
  warning("La serie no es horaria continua: revisar el orden dia-mes de las fechas.")
}

if (nrow(df) == 0) stop("CSV sin datos.")

fecha_inicio_graf <- min(df$date)
fecha_fin_graf    <- max(df$date)

# Columnas de casos modelados (Caso_<n>_Modelado), ordenadas por numero de caso
casos <- grep("^Caso_[0-9]+_Modelado$", names(df), value = TRUE)
casos <- casos[order(as.integer(gsub("\\D", "", casos)))]

# Escenario 8 Calibrado: columna col_esc8_nombre (E_8_Calibrado), sin distinguir
# mayusculas. Si no existe con ese nombre, se usa la primera columna cuyo
# nombre contenga "calibrad".
col_esc8 <- names(df)[tolower(names(df)) == tolower(col_esc8_nombre)]

if (length(col_esc8) == 0) {
  col_esc8 <- grep("calibrad", names(df), ignore.case = TRUE, value = TRUE)
}

if (length(col_esc8) == 0) {
  stop(
    "No se encontro la columna '", col_esc8_nombre, "' (Escenario 8 Calibrado). ",
    "Columnas disponibles: ", paste(names(df), collapse = ", ")
  )
}

col_esc8 <- col_esc8[1]

if (all(is.na(df[[col_esc8]]))) {
  stop(
    "La columna '", col_esc8, "' no tiene valores numericos ",
    "(revisar si las celdas son texto o usan coma decimal)."
  )
}

message(
  "Escenario 8 Calibrado: columna '", col_esc8, "' (",
  sum(!is.na(df[[col_esc8]])), " horas con dato)"
)

# Series modeladas: casos + Escenario 8 Calibrado
series_mod <- tibble(
  columna  = c(casos, col_esc8),
  etiqueta = c(paste("Caso", gsub("\\D", "", casos)), "Escenario 8 Calibrado"),
  sufijo   = c(paste0("Caso", gsub("\\D", "", casos)), "Escenario8_Calibrado")
)

# =========================
# 3. NORMA PRIMARIA SO2
# =========================
# D.S. No 104/2018 MMA (Diario Oficial No 42.355, 16-05-2019),
# art. 3 (anual), art. 4 (24 h) y art. 5 (1 h). Condicion normal: 25 C y 1 atm.
# Con datos horarios solo corresponde graficar la norma de 1 h.

normas_so2 <- tribble(
  ~periodo, ~valor, ~etiqueta,
  "1 h",    350,    "Norma primaria SO2, 1 h: 350 \u00b5g/m\u00b3N (D.S. N\u00b0104/2018 MMA)",
  "24 h",   150,    "Norma primaria SO2, 24 h: 150 \u00b5g/m\u00b3N (D.S. N\u00b0104/2018 MMA)",
  "anual",   60,    "Norma primaria SO2, anual: 60 \u00b5g/m\u00b3N (D.S. N\u00b0104/2018 MMA)"
)

norma_1h <- filter(normas_so2, periodo == "1 h")

# =========================
# 4. SERIES MENSUALES - PROMEDIO Y RANGO MIN-MAX
# =========================

resumen_mensual <- df %>%
  select(date, all_of(c(series_mod$columna, "SO2_obs_margarita"))) %>%
  mutate(mes = as.Date(format(date, "%Y-%m-01", tz = "UTC"))) %>%
  select(-date) %>%
  pivot_longer(-mes, names_to = "variable", values_to = "valor") %>%
  group_by(mes, variable) %>%
  summarise(
    horas_validas = sum(is.finite(valor)),
    promedio = if (horas_validas > 0) mean(valor[is.finite(valor)]) else NA_real_,
    minimo = if (horas_validas > 0) min(valor[is.finite(valor)]) else NA_real_,
    maximo = if (horas_validas > 0) max(valor[is.finite(valor)]) else NA_real_,
    .groups = "drop"
  ) %>%
  complete(mes = seq.Date(min(mes), max(mes), by = "month"), variable,
           fill = list(horas_validas = 0L))

graficar_time_series <- function(df, cfg) {
  datos_graf <- resumen_mensual %>%
    filter(variable %in% unname(cfg$variables)) %>%
    mutate(serie = factor(variable, levels = unname(cfg$variables),
                          labels = names(cfg$variables))) %>%
    arrange(serie, mes)

  if (!any(is.finite(datos_graf$promedio))) return(NA_character_)

  posicion <- position_dodge(width = 8)
  grafico <- ggplot(datos_graf, aes(x = mes, y = promedio, color = serie, group = serie)) +
    geom_errorbar(aes(ymin = minimo, ymax = maximo), width = 4,
                  linewidth = 0.5, alpha = 0.7, position = posicion, na.rm = TRUE) +
    geom_line(linewidth = 0.9, position = posicion, na.rm = TRUE) +
    geom_point(size = 2, position = posicion, na.rm = TRUE) +
    scale_color_manual(values = cfg$colores) +
    scale_x_date(date_breaks = "1 month", date_labels = "%m-%Y",
                 expand = expansion(add = 12)) +
    scale_y_continuous(expand = expansion(mult = c(0.02, 0.05))) +
    labs(x = NULL, y = cfg$ylab, color = NULL,
         caption = "Barras: mínimo y máximo horario de cada mes. Línea: promedio mensual.") +
    theme_minimal(base_size = 12) +
    theme(legend.position = "bottom", axis.text.x = element_text(angle = 45, hjust = 1))

  archivo_png <- file.path(carpeta_series, paste0("Serie_", cfg$estacion, "_",
                          cfg$contaminante, "_Mensual_", cfg$sufijo, ".png"))
  ggsave(archivo_png, plot = grafico, width = 10, height = 5, units = "in", dpi = res_png)
  archivo_png
}

# =========================
# 5. CONFIGURACION DE LAS FIGURAS
# =========================
ylab_so2 <- expression(SO[2] ~ "(" * mu * "g/m"^3 * "N)")
col_caso <- "#0072B2"
col_obs <- "#D55E00"

# Serie modelada vs Observado (Caso 7 y Escenario 8 Calibrado)
cfg_vs_obs <- function(columna, etiqueta, sufijo) {
  leyenda <- paste0(etiqueta, " (modelado)")
  list(estacion = "Margarita", contaminante = "SO2", sufijo = paste0(sufijo, "_vs_Observado"),
       variables = setNames(c(columna, "SO2_obs_margarita"), c(leyenda, "Observado")),
       colores = setNames(c(col_caso, col_obs), c(leyenda, "Observado")), ylab = ylab_so2)
}

# Serie modelada sola (cada caso y el Escenario 8 Calibrado)
cfg_caso_mensual <- function(columna, etiqueta, sufijo) {
  leyenda <- paste0(etiqueta, " (modelado)")
  list(estacion = "Margarita", contaminante = "SO2", sufijo = sufijo,
       variables = setNames(columna, leyenda), colores = setNames(col_caso, leyenda), ylab = ylab_so2)
}

# Grafica cada fila de una tabla de series con la configuracion indicada
graficar_series <- function(tabla, cfg_fun) {
  vapply(
    seq_len(nrow(tabla)),
    function(i) graficar_time_series(df, cfg_fun(tabla$columna[i], tabla$etiqueta[i], tabla$sufijo[i])),
    character(1)
  )
}

# =========================
# 6. EJECUCION - FIGURAS
# =========================
dir.create(carpeta_series, recursive = TRUE, showWarnings = FALSE)
series_vs_obs <- filter(series_mod, sufijo %in% c("Caso7", "Escenario8_Calibrado"))

archivos_png <- c(graficar_series(series_vs_obs, cfg_vs_obs),
                  graficar_series(series_mod,    cfg_caso_mensual))
print(archivos_png)

write.xlsx(resumen_mensual, file.path(carpeta_series, "Resumen_Mensual_SO2.xlsx"), overwrite = TRUE)

# =========================
# 7. EXCEL - % DE HORAS SOBRE LA NORMA PRIMARIA DE 1 H
# =========================
# Hora sobre la norma : concentracion de 1 h > 350 ug/m3N.
# % horas             : horas sobre la norma / horas con dato.
# P99 (D.S. 104/2018, art. 2 letra n): valor de orden k = 0,99 * n (redondeado)
# de las concentraciones de 1 h ordenadas de menor a mayor. La norma de 1 h
# se evalua con este percentil (art. 5), no con horas individuales.

percentil_ds104 <- function(x, q = 0.99) {
  x <- sort(x[!is.na(x)])
  x[max(1, floor(q * length(x) + 0.5))]
}

series_tabla <- c(
  setNames(series_mod$columna, series_mod$etiqueta),
  "Observado (Margarita)" = "SO2_obs_margarita"
)

tabla_excedencias <- df %>%
  select(all_of(series_tabla)) %>%
  pivot_longer(everything(), names_to = "serie", values_to = "valor") %>%
  filter(!is.na(valor)) %>%
  mutate(serie = factor(serie, levels = names(series_tabla))) %>%   # select() ya renombro las columnas
  group_by(serie) %>%
  summarise(
    horas_dato  = n(),
    horas_sobre = sum(valor > norma_1h$valor),
    pct_sobre   = horas_sobre / horas_dato,
    maximo      = max(valor),
    p99         = percentil_ds104(valor),
    .groups     = "drop"
  ) %>%
  mutate(serie = as.character(serie))

unidad <- "\u00b5g/m\u00b3N"

names(tabla_excedencias) <- c(
  "Serie",
  "Horas con dato",
  paste0("Horas > ", norma_1h$valor, " ", unidad),
  paste0("% horas > ", norma_1h$valor, " ", unidad),
  paste0("M\u00e1ximo 1 h (", unidad, ")"),
  paste0("P99 1 h (", unidad, ")")
)

archivo_xlsx <- file.path(carpeta_series, "Excedencias_SO2_Norma_Primaria_1h.xlsx")
filas_datos  <- 4 + seq_len(nrow(tabla_excedencias))

titulo <- paste0(
  "Horas sobre la norma primaria de SO2 de 1 h (", norma_1h$valor, " ", unidad,
  ", D.S. N\u00b0104/2018 MMA) - Estaci\u00f3n Margarita"
)

subtitulo <- paste0(
  "Periodo: ", format(fecha_inicio_graf, "%d-%m-%Y %H:%M"),
  " a ", format(fecha_fin_graf, "%d-%m-%Y %H:%M"),
  ". % = horas sobre la norma / horas con dato."
)

wb <- createWorkbook()
addWorksheet(wb, "Excedencias 1 h")

writeData(wb, 1, titulo,    startRow = 1)
writeData(wb, 1, subtitulo, startRow = 2)
writeData(
  wb, 1, tabla_excedencias,
  startRow    = 4,
  headerStyle = createStyle(textDecoration = "bold", border = "Bottom",
                            wrapText = TRUE, valign = "center")
)

addStyle(wb, 1, createStyle(textDecoration = "bold"), rows = 1, cols = 1)
addStyle(wb, 1, createStyle(numFmt = "0.00%"), rows = filas_datos, cols = 4,   gridExpand = TRUE)
addStyle(wb, 1, createStyle(numFmt = "0.0"),   rows = filas_datos, cols = 5:6, gridExpand = TRUE)
setColWidths(wb, 1, cols = 1:6, widths = c(24, 15, 20, 22, 22, 18))

saveWorkbook(wb, archivo_xlsx, overwrite = TRUE)

print(tabla_excedencias)
print(archivo_xlsx)
