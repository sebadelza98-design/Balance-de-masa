# =====================================================================
# SERIES DE TIEMPO SO2 - ESTACION MARGARITA (datos horarios 2023)
#   Figura 1: Caso 7 (modelado) vs Observado
#   Figura 2: Caso 7 (modelado) vs Norma primaria de calidad del aire SO2
#
# Entrada : Consolidado_Modelacion_Casos.csv
#           (date, Caso_7_Modelado, ..., Caso_4_Modelado, SO2_obs_margarita)
# Salida  : <carpeta_series>/Serie_<estacion>_<contaminante>_<sufijo>.png
# =====================================================================

library(readr)
library(dplyr)
library(tidyr)
library(ggplot2)

# =========================
# 1. PARAMETROS
# =========================

carpeta_proyecto <- "C:/Users/sebad/Desktop/Proyecto Chagres"
archivo_csv      <- file.path(carpeta_proyecto, "Consolidado_Modelacion_Casos.csv")  # editar si el CSV esta en otra carpeta
carpeta_series   <- carpeta_proyecto   # las figuras se guardan aqui (sin subcarpetas)
res_png          <- 1000               # resolucion PNG (dpi)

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

if (any(diff(as.numeric(df$date)) != 3600)) {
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

# =========================
# 4. TIME SERIES - PUNTOS (con norma y banda P5-P95 opcionales)
# =========================
# cfg$variables    : vector con nombre (leyenda) = columna del CSV
# cfg$colores      : vector con nombre (leyenda) = color
# cfg$normas       : NULL o data.frame con columnas valor y etiqueta (linea horizontal)
# cfg$banda_p5_p95 : NULL o nombres (leyenda) de las series con banda P5-P95

graficar_time_series <- function(df, cfg) {

  faltan <- setdiff(unname(cfg$variables), names(df))
  if (length(faltan) > 0) {
    warning("Columnas no encontradas en el CSV: ", paste(faltan, collapse = ", "))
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
# 5. CONFIGURACION DE LAS DOS FIGURAS
# =========================

ylab_so2 <- expression(SO[2] ~ "(" * mu * "g/m"^3 * "N)")

col_caso7 <- c("Caso 7 (modelado)" = "#0072B2")
col_obs   <- c("Observado"         = "#D55E00")

# Figura 1: Caso 7 vs Observado
cfg_caso7_obs <- list(
  estacion     = "Margarita",
  contaminante = "SO2",
  sufijo       = "Caso7_vs_Observado",
  variables    = c(
    "Caso 7 (modelado)" = "Caso_7_Modelado",
    "Observado"         = "SO2_obs_margarita"
  ),
  colores      = c(col_caso7, col_obs),
  ylab         = ylab_so2,
  normas       = NULL,
  banda_p5_p95 = NULL   # ej.: "Observado" para dibujar su banda P5-P95
)

# Figura 2: solo Caso 7 vs norma primaria SO2 (1 h)
cfg_caso7_norma <- list(
  estacion     = "Margarita",
  contaminante = "SO2",
  sufijo       = "Caso7_vs_Norma_Primaria",
  variables    = c("Caso 7 (modelado)" = "Caso_7_Modelado"),
  colores      = col_caso7,
  ylab         = ylab_so2,
  normas       = filter(normas_so2, periodo == "1 h"),
  banda_p5_p95 = NULL   # ej.: "Caso 7 (modelado)"
)

# =========================
# 6. EJECUCION
# =========================

archivos_png <- c(
  graficar_time_series(df, cfg_caso7_obs),
  graficar_time_series(df, cfg_caso7_norma)
)

print(archivos_png)
