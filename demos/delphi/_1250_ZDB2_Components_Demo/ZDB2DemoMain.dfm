object ZDB2DemoForm: TZDB2DemoForm
  Left = 0
  Top = 0
  Caption = 'ZDB2 '#32452#20214#21253#28436#31034' - '#20851#31995#25968#25454#24211#23618
  ClientHeight = 860
  ClientWidth = 1400
  Color = clBtnFace
  Constraints.MinHeight = 660
  Constraints.MinWidth = 1080
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnClose = FormClose
  PixelsPerInch = 96
  TextHeight = 21
  object Pages: TPageControl
    Left = 0
    Top = 0
    Width = 1400
    Height = 838
    ActivePage = TabOverview
    Align = alClient
    Font.Height = -16
    Font.Name = 'Segoe UI'
    Font.Style = []
    ParentFont = False
    TabOrder = 0
    object TabOverview: TTabSheet
      Caption = '1 '#24635#35272
      object pnlOverviewHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblOverviewUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#36825#22871#28436#31034#29992' ZDB2Components '#25511#20214#21253#25645#36215#26469#65292#36880#39029#23637#31034' ZDB2 '#20851#31995#23618#30340#33021#21147#38754#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblOverviewPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#28857#39029#31614#26631#39064#20999#25442#39029#38754#65307#26412#39029#20004#20010#25353#38062#20998#21035#37325#24314#31034#20363#24211#12289#25171#24320#25968#25454#30446#24405#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object memoOverview: TMemo
        Left = 12
        Top = 96
        Width = 1330
        Height = 560
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 1
        WordWrap = False
      end
      object btnRebuild: TButton
        Left = 12
        Top = 670
        Width = 340
        Height = 36
        Anchors = [akLeft, akBottom]
        Caption = #37325#24314#31034#20363#24211#65288#28165#31354#24182#37325#26032#28748' 12 '#34892#65289
        TabOrder = 2
        OnClick = On_Rebuild_DB
      end
      object btnOpenDir: TButton
        Left = 366
        Top = 670
        Width = 300
        Height = 36
        Anchors = [akLeft, akBottom]
        Caption = #22312#36164#28304#31649#29702#22120#20013#25171#24320#25968#25454#30446#24405
        TabOrder = 3
        OnClick = On_Open_Dir
      end
    end
    object TabDataset: TTabSheet
      Caption = '2 '#25968#25454#38598
      object pnlDatasetHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblDatasetUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#25226#25511#20214#21253#37324#30340' TZDB2DataSet '#32465#21040' TDBGrid'#65292#32763#39029#12289#25913#21333#20803#26684#12289#25552#20132#12289#21024#38500#37117#36208#26631#20934' TDataSet '#25509#21475#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblDatasetPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#20808#28857#8220#37325#26032#25171#24320#8221#35013#25968#25454' '#8594' '#28857#32593#26684#21333#20803#26684#30452#25509#25913' '#8594' '#28857#8220#25552#20132#8221#33853#30424#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object btnReload: TButton
        Left = 12
        Top = 96
        Width = 120
        Height = 36
        Caption = #37325#26032#25171#24320
        TabOrder = 1
        OnClick = On_Reload
      end
      object btnAppend: TButton
        Left = 140
        Top = 96
        Width = 110
        Height = 36
        Caption = #26032#22686#34892
        TabOrder = 2
        OnClick = On_Append
      end
      object btnPost: TButton
        Left = 258
        Top = 96
        Width = 100
        Height = 36
        Caption = #25552#20132
        TabOrder = 3
        OnClick = On_Post
      end
      object btnCancelEdit: TButton
        Left = 366
        Top = 96
        Width = 100
        Height = 36
        Caption = #21462#28040
        TabOrder = 4
        OnClick = On_Cancel
      end
      object btnDelete: TButton
        Left = 474
        Top = 96
        Width = 140
        Height = 36
        Caption = #21024#38500#24403#21069#34892
        TabOrder = 5
        OnClick = On_Delete
      end
      object lblRowCount: TLabel
        Left = 640
        Top = 102
        Width = 660
        Height = 24
        Caption = #26410#25171#24320
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
      end
      object gridData: TDBGrid
        Left = 12
        Top = 146
        Width = 1330
        Height = 600
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 6
        TitleFont.Height = -16
        TitleFont.Name = 'Segoe UI'
        TitleFont.Style = []
      end
    end
    object TabSQL: TTabSheet
      Caption = '3 SQL '#25511#21046#21488
      object pnlSQLHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblSQLUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#22312#19968#24352#34920#19978#25191#34892' CREATE / INSERT / SELECT / UPDATE / DELETE'#65292#32467#26524#33853#26684#23376#65292#32791#26102#19982#24433#21709#34892#25968#33853#26085#24535#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblSQLPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#22312#24038#19978#25991#26412#26694#37324#25913' SQL '#8594' '#28857#8220#25191#34892#8221' '#8594' '#32467#26524#26174#31034#22312#21491#20391#26684#23376#65292#26085#24535#22312#19979#26041#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object memoSQL: TMemo
        Left = 12
        Top = 96
        Width = 660
        Height = 300
        Anchors = [akLeft, akTop]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ScrollBars = ssBoth
        TabOrder = 1
      end
      object btnRunSQL: TButton
        Left = 12
        Top = 404
        Width = 120
        Height = 36
        Caption = #25191#34892
        TabOrder = 2
        OnClick = On_SQL_Execute
      end
      object gridSQL: TStringGrid
        Left = 686
        Top = 96
        Width = 656
        Height = 344
        Anchors = [akLeft, akTop, akRight]
        ColCount = 1
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goColSizing, goRowSelect]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 3
      end
      object memoSQLLog: TMemo
        Left = 12
        Top = 452
        Width = 1330
        Height = 300
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 4
        WordWrap = False
      end
    end
    object TabTools: TTabSheet
      Caption = '4 '#24037#20855#38142
      object pnlToolsHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblToolsUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#23548#20986' CSV '#19982' JSON'#12289#25972#24211#22791#20221#36824#21407#12289#37325#24314#21387#32553#65292#20197#21450#19968#27425#8220#20889#20837#21518#22238#28378#8221#30340#20107#21153#28436#31034#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblToolsPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#20381#27425#28857#36825#25490#25353#38062#65292#27599#27493#32467#26524#20889#36827#19979#26041#26085#24535#65307#20135#29289#33853#22312#31034#20363#24211#30446#24405#30340' out '#23376#30446#24405#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object btnExportCSV: TButton
        Left = 12
        Top = 96
        Width = 130
        Height = 36
        Caption = #23548#20986' CSV'
        TabOrder = 1
        OnClick = On_Export_CSV
      end
      object btnImportCSV: TButton
        Left = 150
        Top = 96
        Width = 130
        Height = 36
        Caption = #23548#20837' CSV'
        TabOrder = 2
        OnClick = On_Import_CSV
      end
      object btnExportJSON: TButton
        Left = 288
        Top = 96
        Width = 130
        Height = 36
        Caption = #23548#20986' JSON'
        TabOrder = 3
        OnClick = On_Export_JSON
      end
      object btnBackup: TButton
        Left = 426
        Top = 96
        Width = 130
        Height = 36
        Caption = #25972#24211#22791#20221
        TabOrder = 4
        OnClick = On_Backup
      end
      object btnRestore: TButton
        Left = 564
        Top = 96
        Width = 130
        Height = 36
        Caption = #25972#24211#36824#21407
        TabOrder = 5
        OnClick = On_Restore
      end
      object btnCompact: TButton
        Left = 702
        Top = 96
        Width = 130
        Height = 36
        Caption = #21387#32553#37325#24314
        TabOrder = 6
        OnClick = On_Compact
      end
      object btnTrans: TButton
        Left = 840
        Top = 96
        Width = 200
        Height = 36
        Caption = #20107#21153#65306#20889#20837#21518#22238#28378
        TabOrder = 7
        OnClick = On_Trans_Rollback
      end
      object memoToolsLog: TMemo
        Left = 12
        Top = 150
        Width = 1330
        Height = 600
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 8
        WordWrap = False
      end
    end
    object TabScript: TTabSheet
      Caption = '5 '#33050#26412#24341#25806
      object pnlScriptHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblScriptUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#19968#27573#25991#26412#39537#21160#32500#25252#20316#19994#65292'ECHO / BACKUP / COMPACT / EXPORT '#19982' SQL '#28151#25490#65292#36935#38169#21363#20572#24182#25253#20986#34892#21495#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblScriptPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#28857#8220#36816#34892#33050#26412#8221#65292#19979#26041#26085#24535#25353#35821#21477#36880#26465#25171#21360#25104#21151#19982#21542#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object memoScript: TMemo
        Left = 12
        Top = 96
        Width = 1330
        Height = 240
        Anchors = [akLeft, akTop, akRight]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ScrollBars = ssBoth
        TabOrder = 1
      end
      object btnRunScript: TButton
        Left = 12
        Top = 344
        Width = 130
        Height = 36
        Caption = #36816#34892#33050#26412
        TabOrder = 2
        OnClick = On_Run_Script
      end
      object memoScriptLog: TMemo
        Left = 12
        Top = 388
        Width = 1330
        Height = 340
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 3
        WordWrap = False
      end
    end
    object TabBench: TTabSheet
      Caption = '6 '#35268#27169#19982#21534#21520
      object pnlBenchHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblBenchUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#29616#22330#24314#19977#26723#35268#27169#30340#34920#65292#20998#21035#37327#8220#25171#24320#8221#19982#8220#20840#34920#25195#25551#8221#65292#32467#26524#19978#34920#20063#19978#26609#29366#22270#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblBenchPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#28857#8220#36305#19977#26723#22522#20934#8221#65292#36827#24230#20889#36827#19979#26041#26085#24535#65292#23436#25104#21518#34920#26684#19982#26609#29366#22270#21516#26102#21047#26032#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object btnBenchRun: TButton
        Left = 12
        Top = 96
        Width = 360
        Height = 36
        Caption = #36305#19977#26723#22522#20934#65288'1k / 10k / 100k'#65289
        TabOrder = 1
        OnClick = On_Bench_Run
      end
      object gridBench: TStringGrid
        Left = 12
        Top = 146
        Width = 560
        Height = 150
        Anchors = [akLeft, akTop]
        ColCount = 4
        DefaultRowHeight = 24
        FixedCols = 1
        RowCount = 4
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goColSizing]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 2
      end
      object paintBench: TPaintBox
        Left = 590
        Top = 146
        Width = 730
        Height = 250
        Anchors = [akLeft, akTop, akRight]
        OnPaint = On_Bench_Paint
      end
      object memoBenchLog: TMemo
        Left = 12
        Top = 410
        Width = 1318
        Height = 350
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 3
        WordWrap = False
      end
    end
    object TabPower: TTabSheet
      Caption = '7 '#26029#30005#19982#33258#24840
      object pnlPowerHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblPowerUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#23376#36827#31243#25345#32493#20889#20837#26102#34987#25972#36827#31243#32467#26463#65292#29238#36827#31243#37325#24320#21516#19968#24352#34920#36880#34892#26657#39564#65307#20877#25226#21103#26412#25130#26029#65292#39564#35777#25439#22351#20250#34987#25253#20986#32780#19981#26159#38745#40664#21464#31354#34920#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblPowerPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#20808#28857#9312#30475#26029#28857#25968#19982#24674#22797#34892#25968#65292#20877#28857#9313#30475#23427#25253#38169#36824#26159#33258#24840#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object btnPowerRun: TButton
        Left = 12
        Top = 96
        Width = 380
        Height = 36
        Caption = #9312' '#20889#20837#20013#31361#28982#26029#30005#65288#23376#36827#31243#34987#32467#26463#65289
        TabOrder = 1
        OnClick = On_Power_Run
      end
      object btnPowerTamper: TButton
        Left = 404
        Top = 96
        Width = 380
        Height = 36
        Caption = #9313' '#25130#26029#19968#20010#21103#26412#65292#30475#23427#25253#38169#36824#26159#33258#24840
        TabOrder = 2
        OnClick = On_Power_Tamper
      end
      object memoPowerLog: TMemo
        Left = 12
        Top = 146
        Width = 1318
        Height = 600
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 3
        WordWrap = True
      end
    end
    object TabAbout: TTabSheet
      Caption = '8 '#20851#20110
      object pnlAboutHead: TPanel
        Left = 0
        Top = 0
        Width = 1392
        Height = 88
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object lblAboutUse: TLabel
          Left = 12
          Top = 8
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #29992#36884#65306#20004#20010#25511#20214#21253#30340#36335#24452#12289#23433#35013#26041#24335#19982#26412#27425#28436#31034#29992#21040#30340#21333#20803#28165#21333#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object lblAboutPath: TLabel
          Left = 12
          Top = 44
          Width = 1250
          Height = 30
          Anchors = [akLeft, akTop, akRight]
          AutoSize = False
          Caption = #28857#20987#36335#24452#65306#26080#38656#28857#20987#65292#26412#39029#26159#35828#26126#39029#12290
          Font.Height = -16
          Font.Name = 'Segoe UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
      end
      object memoAbout: TMemo
        Left = 12
        Top = 96
        Width = 1330
        Height = 620
        Anchors = [akLeft, akTop, akRight, akBottom]
        Font.Height = -16
        Font.Name = 'Segoe UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 1
        WordWrap = False
      end
    end
  end
  object StatusBar: TStatusBar
    Left = 0
    Top = 838
    Width = 1400
    Height = 28
    Align = alBottom
    Font.Height = -16
    Font.Name = 'Segoe UI'
    Font.Style = []
    Panels = <>
    SimplePanel = True
    UseSystemFont = False
  end
end
