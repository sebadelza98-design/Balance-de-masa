# =====================================================================
# SERIES DE TIEMPO SO2 - ESTACION MARGARITA (datos horarios 2023)
#   Figuras vs Observado : Caso 7 y Escenario 8 Calibrado
#   Figuras vs Norma     : cada caso/escenario vs Norma primaria SO2 (1 h)
#   Excel                : % de horas sobre la norma primaria de 1 h
#
# Entrada : Consolidado_Modelacion_Casos.xlsx (o .csv)
#           date, Caso_<n>_Modelado, E_8_Calibrado, SO2_obs_margarita
# Salida  : <carpeta_series>/Serie_<estacion>_<contaminante>_<sufijo>.png
#           <carpeta_series>/Excedencias_SO2_Norma_Primaria_1h.xlsx
# =====================================================================

library(readr)
library(readxl)
library(dplyr)
library(tidyr)
library(ggplot2)
library(openxlsx)

# =========================
# 1. PARAMETROS
# =========================

carpeta_proyecto <- "C:/Users/sebad/Desktop/Proyecto Chagres"
archivo_datos    <- file.path(carpeta_proyecto, "Consolidado_Modelacion_Casos.xlsx")  # .xlsx o .csv
carpeta_series   <- carpeta_proyecto   # figuras y Excel se guardan aqui (sin subcarpetas)
res_png          <- 1000               # resolucion PNG (dpi)
col_esc8_nombre  <- "E_8_Calibrado"    # columna del Escenario 8 calibrado en los datos

# =========================
# 2. LECTURA DE DATOS (.xlsx o .csv)
# =========================

if (grepl("\\.xlsx?$", archivo_datos, ignore.case = TRUE)) {
  n_col <- ncol(read_excel(archivo_datos, n_max = 0))
  df    <- read_excel(archivo_datos, col_types = c("list", rep("numeric", n_col - 1)))
} else {
  df <- read_csv(
    archivo_datos,
    col_types = cols(
      date = col_character(),
      .default = col_double()
    ),
    na = c("", "NA", "NaN")
  )
}

names(df) <- trimws(names(df))   # sin espacios al inicio/fin en los encabezados

# Fechas: celdas de texto dd-mm-aaaa HH:MM (dias 13-31) y celdas con formato
# fecha (dias 1-12) en las que Excel invirtio dia y mes. Se prueban ambas
# lecturas y se usa la que da una serie horaria continua.
# UTC evita huecos/duplicados por cambio de hora de verano.

convertir_fechas <- function(x, formato_celdas_fecha) {

  texto <- vapply(
    x,
    function(v) {
      if (inherits(v, "POSIXct")) {
        format(v + 30, formato_celdas_fecha, tz = "UTC")   # +30 s: redondeo al minuto
      } else {
        as.character(v)
      }
    },
    character(1)
  )

  as.POSIXct(
    gsub("/", "-", trimws(texto), fixed = TRUE),
    format = "%d-%m-%Y %H:%M",
    tz = "UTC"
  )
}

es_horaria <- function(f) !anyNA(f) && all(diff(as.numeric(f)) == 3600)

fecha_invertida <- convertir_fechas(df$date, "%m-%d-%Y %H:%M")
fecha_directa   <- convertir_fechas(df$date, "%d-%m-%Y %H:%M")

df$date <- if (es_horaria(fecha_invertida) || !es_horaria(fecha_directa)) {
  fecha_invertida
} else {
  fecha_directa
}

if (anyNA(df$date)) {
  stop(
    "Fechas no reconocidas en las filas: ",
    paste(head(which(is.na(df$date)), 10), collapse = ", ")
  )
}

if (!es_horaria(df$date)) {
  warning("La serie no es horaria continua: revisar el orden dia-mes de las fechas.")
}

fecha_inicio_graf <- min(df$date)
fecha_fin_graf    <- max(df$date)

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
# 4. TIME SERIES - PUNTOS (con norma y banda P5-P95 opcionales)
# =========================
# cfg$variables    : vector con nombre (leyenda) = columna de datos
# cfg$colores      : vector con nombre (leyenda) = color
# cfg$normas       : NULL o data.frame con columnas valor y etiqueta (linea horizontal)
# cfg$banda_p5_p95 : NULL o nombres (leyenda) de las series con banda P5-P95

graficar_time_series <- function(df, cfg) {

  faltan <- setdiff(unname(cfg$variables), names(df))
  if (length(faltan) > 0) {
    warning("Columnas no encontradas en los datos: ", paste(faltan, collapse = ", "))
    return(NA_character_)
  }

  datos_graf <- df %>%
    select(date, all_of(unname(cfg$variables))) %>%
    pivot_longer(-date, names_to = "variable", values_to = "valor") %>%
    mutate(
      valor = as.numeric(valor),
      serie = factor(
        variable,
        levels = unname(cfg$variables),
        labels = names(cfg$variables)
      )
    ) %>%
    arrange(serie)   # la ultima serie de cfg$variables se dibuja al frente

  if (all(is.na(datos_graf$valor))) {
    return(NA_character_)
  }

  dir.create(
    carpeta_series,
    recursive = TRUE,
    showWarnings = FALSE
  )

  archivo_png <- file.path(
    carpeta_series,
    paste0(
      "Serie_",
      cfg$estacion,
      "_",
      cfg$contaminante,
      "_",
      cfg$sufijo,
      ".png"
    )
  )

  grafico <- ggplot(
    datos_graf,
    aes(x = date)
  )

  # Banda P5-P95 (opcional, una por serie indicada)
  for (s in cfg$banda_p5_p95) {

    valores_s <- datos_graf$valor[datos_graf$serie == s]

    p5 <- quantile(
      valores_s,
      probs = 0.05,
      na.rm = TRUE,
      names = FALSE
    )

    p95 <- quantile(
      valores_s,
      probs = 0.95,
      na.rm = TRUE,
      names = FALSE
    )

    grafico <- grafico +
      annotate(
        "rect",
        xmin = fecha_inicio_graf,
        xmax = fecha_fin_graf,
        ymin = p5,
        ymax = p95,
        fill = cfg$colores[[s]],
        alpha = 0.20
      ) +
      geom_hline(
        yintercept = c(p5, p95),
        color = cfg$colores[[s]],
        linetype = "dashed",
        linewidth = 0.4
      )
  }

  grafico <- grafico +
    geom_point(
      aes(
        y = valor,
        color = serie
      ),
      size = 0.6,
      alpha = 0.6,
      na.rm = TRUE
    )

  # Norma (opcional): linea horizontal con leyenda propia
  if (!is.null(cfg$normas)) {

    normas <- cfg$normas %>%
      mutate(etiqueta = factor(etiqueta, levels = unique(etiqueta)))

    grafico <- grafico +
      geom_hline(
        data = normas,
        aes(
          yintercept = valor,
          linetype = etiqueta
        ),
        color = "#B2182B",
        linewidth = 0.7
      ) +
      scale_linetype_manual(
        values = c("dashed", "dotdash", "dotted")[seq_len(nrow(normas))]
      )
  }

  if (!is.null(cfg$colores)) {
    grafico <- grafico +
      scale_color_manual(values = cfg$colores)
  }

  grafico <- grafico +
    scale_x_datetime(
      date_breaks = "3 months",
      date_labels = "%b-%Y",
      limits = c(
        fecha_inicio_graf,
        fecha_fin_graf
      ),
      expand = c(0, 0)
    ) +
    scale_y_continuous(
      expand = expansion(mult = c(0.02, 0.05))
    ) +
    labs(
      y = cfg$ylab,
      x = NULL,
      color = NULL,
      linetype = NULL
    ) +
    guides(
      color = guide_legend(
        order = 1,
        override.aes = list(size = 2.5, alpha = 1)
      ),
      linetype = guide_legend(order = 2, ncol = 1)
    ) +
    theme_minimal(base_size = 12) +
    theme(
      legend.position = "bottom",
      legend.title = element_blank(),
      axis.text.x = element_text(
        angle = 0,
        vjust = 1
      )
    )

  png(
    archivo_png,
    width = 10,
    height = 5,
    units = "in",
    res = res_png
  )
  on.exit(dev.off(), add = TRUE)

  print(grafico)

  return(archivo_png)
}

# =========================
# 5. SERIES MODELADAS Y CONFIGURACION DE LAS FIGURAS
# =========================

ylab_so2 <- expression(SO[2] ~ "(" * mu * "g/m"^3 * "N)")

col_mod <- "#0072B2"
col_obs <- "#D55E00"

# Casos: columnas Caso_<n>_Modelado, ordenadas por numero de caso
casos <- grep("^Caso_[0-9]+_Modelado$", names(df), value = TRUE)
casos <- casos[order(as.integer(gsub("\\D", "", casos)))]

series_mod <- tibble(
  columna  = casos,
  etiqueta = paste("Caso", gsub("\\D", "", casos)),
  sufijo   = paste0("Caso", gsub("\\D", "", casos))
)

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

series_mod <- bind_rows(
  series_mod,
  tibble(
    columna  = col_esc8,
    etiqueta = "Escenario 8 Calibrado",
    sufijo   = "Escenario8_Calibrado"
  )
)

# Serie modelada vs Observado
cfg_vs_obs <- function(columna, etiqueta, sufijo) {

  leyenda <- paste0(etiqueta, " (modelado)")

  list(
    estacion     = "Margarita",
    contaminante = "SO2",
    sufijo       = paste0(sufijo, "_vs_Observado"),
    variables    = setNames(c(columna, "SO2_obs_margarita"), c(leyenda, "Observado")),
    colores      = setNames(c(col_mod, col_obs), c(leyenda, "Observado")),
    ylab         = ylab_so2,
    normas       = NULL,
    banda_p5_p95 = NULL   # ej.: "Observado" para dibujar su banda P5-P95
  )
}

# Serie modelada vs norma primaria SO2 (1 h)
cfg_vs_norma <- function(columna, etiqueta, sufijo) {

  leyenda <- paste0(etiqueta, " (modelado)")

  list(
    estacion     = "Margarita",
    contaminante = "SO2",
    sufijo       = paste0(sufijo, "_vs_Norma_Primaria"),
    variables    = setNames(columna, leyenda),
    colores      = setNames(col_mod, leyenda),
    ylab         = ylab_so2,
    normas       = norma_1h,
    banda_p5_p95 = NULL   # ej.: leyenda, para dibujar su banda P5-P95
  )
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

series_vs_obs <- filter(series_mod, sufijo %in% c("Caso7", "Escenario8_Calibrado"))

archivos_png <- c(
  graficar_series(series_vs_obs, cfg_vs_obs),
  graficar_series(series_mod,    cfg_vs_norma)
)

print(archivos_png)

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
  mutate(serie = factor(serie, levels = names(series_tabla))) %>%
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
