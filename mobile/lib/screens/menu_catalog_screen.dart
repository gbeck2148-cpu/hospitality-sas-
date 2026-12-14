import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../data/mobile_image_upload.dart';
import '../ui/network_photo.dart';
import '../ui/mobile_theme.dart';

class MenuCatalogScreen extends StatefulWidget {
  const MenuCatalogScreen({
    super.key,
    required this.session,
    this.initialVenueId,
  });

  final MobileSession session;
  final String? initialVenueId;

  @override
  State<MenuCatalogScreen> createState() => _MenuCatalogScreenState();
}

class _MenuCatalogScreenState extends State<MenuCatalogScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _items = [];
  String? _venueId;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;
  final Set<String> _uploadingPhotoIds = {};

  @override
  void initState() {
    super.initState();
    _venueId = widget.initialVenueId;
    _tabs = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final venues = await hospitalityApi.getRows(
        'venues',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      String? venueId = _venueId;
      if (venueId != null &&
          !venues.any((venue) => _string(venue, 'id') == venueId)) {
        venueId = null;
      }
      venueId ??= venues.length == 1 ? _string(venues.single, 'id') : null;
      if (venueId == null) {
        setState(() {
          _venues = venues;
          _categories = [];
          _items = [];
          _loading = false;
        });
        return;
      }
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'menu-categories',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId},
        ),
        hospitalityApi.getJson(
          'menu-items',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {'venueId': venueId, 'page': '1', 'pageSize': '100'},
        ),
      ]);
      final itemsPage = responses[1];
      if (itemsPage is! Map || itemsPage['items'] is! List) {
        throw const FormatException('The menu items response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _venueId = venueId;
        _venues = venues;
        _categories = responses[0] as List<Map<String, dynamic>>;
        _items = (itemsPage['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _runAction(
    Future<dynamic> Function() action,
    String successMessage,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() => _notice = successMessage);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createCategory() async {
    if (_venueId == null) return;
    final nameController = TextEditingController();
    final orderController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create menu category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Category name'),
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextField(
              controller: orderController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Display order'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: nameController.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) {
      nameController.dispose();
      orderController.dispose();
      return;
    }
    final name = nameController.text.trim();
    final displayOrder = int.tryParse(orderController.text.trim());
    nameController.dispose();
    orderController.dispose();
    if (displayOrder == null) {
      setState(() => _error = 'Enter a whole-number display order.');
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'menu-categories',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'venueId': _venueId, 'name': name, 'displayOrder': displayOrder},
      ),
      'Menu category created.',
    );
  }

  Future<void> _editCategory(Map<String, dynamic> category) async {
    final id = _string(category, 'id');
    if (id == null) return;
    final nameController = TextEditingController(
      text: _string(category, 'name') ?? '',
    );
    final orderController = TextEditingController(
      text: category['displayOrder']?.toString() ?? '',
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit menu category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Category name'),
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextField(
              controller: orderController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Display order'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: nameController.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) {
      nameController.dispose();
      orderController.dispose();
      return;
    }
    final name = nameController.text.trim();
    final displayOrder = int.tryParse(orderController.text.trim());
    nameController.dispose();
    orderController.dispose();
    if (displayOrder == null) {
      setState(() => _error = 'Enter a whole-number display order.');
      return;
    }
    await _runAction(
      () => hospitalityApi.putJson(
        'menu-categories/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'name': name, 'displayOrder': displayOrder},
      ),
      'Menu category updated.',
    );
  }

  Future<void> _deleteCategory(Map<String, dynamic> category) async {
    final id = _string(category, 'id');
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete menu category?'),
        content: const Text('Menu items will lose their category assignment.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runAction(
      () => hospitalityApi.deleteJson(
        'menu-categories/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      ),
      'Menu category deleted.',
    );
  }

  Future<void> _createItem() async {
    if (_venueId == null) return;
    final nameController = TextEditingController();
    final skuController = TextEditingController();
    final priceController = TextEditingController();
    final descriptionController = TextEditingController();
    String? categoryId;
    MobileImageUpload? selectedImage;
    String? imageError;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create menu item'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: skuController,
                  decoration: const InputDecoration(labelText: 'SKU'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: priceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Price'),
                ),
                const SizedBox(height: MobileSpacing.xs),
                DropdownButtonFormField<String>(
                  initialValue: categoryId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Uncategorized'),
                    ),
                    for (final category in _categories)
                      if (_string(category, 'id') case final String id)
                        DropdownMenuItem(
                          value: id,
                          child: Text(_string(category, 'name') ?? 'Category'),
                        ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => categoryId = value),
                ),
                const SizedBox(height: MobileSpacing.xs),
                TextField(
                  controller: descriptionController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: MobileSpacing.sm),
                if (selectedImage case final image?)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(MobileRadius.control),
                    child: Image.memory(
                      image.bytes,
                      width: MobileLayout.thumbnailWidth,
                      height: MobileLayout.thumbnailHeight,
                      fit: BoxFit.cover,
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final image = await MobileImageUpload.pickFromGallery();
                      if (image != null && context.mounted) {
                        setDialogState(() {
                          selectedImage = image;
                          imageError = null;
                        });
                      }
                    } catch (error) {
                      if (context.mounted) {
                        setDialogState(() => imageError = error.toString());
                      }
                    }
                  },
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    selectedImage == null ? 'Add menu photo' : 'Change photo',
                  ),
                ),
                if (imageError != null)
                  Text(
                    imageError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: nameController.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) {
      nameController.dispose();
      skuController.dispose();
      priceController.dispose();
      descriptionController.dispose();
      return;
    }
    final name = nameController.text.trim();
    final sku = skuController.text.trim();
    final price = double.tryParse(priceController.text.trim());
    final description = descriptionController.text.trim();
    nameController.dispose();
    skuController.dispose();
    priceController.dispose();
    descriptionController.dispose();
    if (price == null || !price.isFinite || price < 0) {
      setState(() => _error = 'Enter a valid menu price.');
      return;
    }
    await _runAction(
      () async {
        final response = await hospitalityApi.postJson(
          'menu-items',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'venueId': _venueId,
            'name': name,
            'category': null,
            'menuCategoryId': categoryId,
            'price': price,
            'description': description.isEmpty ? null : description,
            'sku': sku.isEmpty ? null : sku,
          },
        );
        if (selectedImage != null) {
          final id = response is Map
              ? _string(Map<String, dynamic>.from(response), 'id')
              : null;
          if (id == null) {
            throw const ApiFailure(
              'The menu item was created, but its ID was not returned for the photo.',
            );
          }
          await selectedImage!.upload(
            hospitalityApi,
            tenant: widget.session.tenant,
            path: 'menu-items/$id/photos',
          );
        }
      },
      selectedImage == null
          ? 'Menu item created.'
          : 'Menu item created with photo.',
    );
  }

  Future<void> _setAvailability(Map<String, dynamic> item) async {
    final id = _string(item, 'id');
    if (id == null) return;
    final available = item['isAvailable'] == true;
    await _runAction(
      () => hospitalityApi.postJson(
        'menu-items/$id/availability',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'isAvailable': !available,
          'reason': available ? 'Unavailable from mobile menu workspace' : null,
        },
      ),
      available ? 'Menu item disabled.' : 'Menu item enabled.',
    );
  }

  Future<void> _deleteItem(Map<String, dynamic> item) async {
    final id = _string(item, 'id');
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deactivate menu item?'),
        content: Text(_string(item, 'name') ?? 'This menu item'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runAction(
      () => hospitalityApi.deleteJson(
        'menu-items/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      ),
      'Menu item deactivated.',
    );
  }

  Future<void> _uploadItemPhoto(Map<String, dynamic> item) async {
    final id = _string(item, 'id');
    if (id == null || _uploadingPhotoIds.contains(id)) return;
    setState(() => _uploadingPhotoIds.add(id));
    try {
      final image = await MobileImageUpload.pickFromGallery();
      if (image == null || !mounted) return;
      final response = await image.upload(
        hospitalityApi,
        tenant: widget.session.tenant,
        path: 'menu-items/$id/photos',
      );
      if (response is! Map ||
          response['photoUrl'] is! String ||
          (response['photoUrl'] as String).trim().isEmpty) {
        throw const ApiFailure('The menu photo upload response is invalid.');
      }
      if (!mounted) return;
      setState(() => _notice = 'Menu item photo uploaded.');
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not upload menu photo: $error');
      }
    } finally {
      if (mounted) setState(() => _uploadingPhotoIds.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Menu'),
      bottom: TabBar(
        controller: _tabs,
        tabs: const [
          Tab(text: 'Menu items'),
          Tab(text: 'Categories'),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Refresh menu',
          onPressed: _loading || _saving ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _saving
          ? null
          : () => _tabs.index == 0 ? _createItem() : _createCategory(),
      icon: const Icon(Icons.add),
      label: Text(_tabs.index == 0 ? 'Create item' : 'Create category'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _MenuError(message: _error!, onRetry: _load)
        : RefreshIndicator(
            onRefresh: _load,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MobileSpacing.fieldInset,
                    MobileSpacing.sm,
                    MobileSpacing.fieldInset,
                    0,
                  ),
                  child: DropdownButtonFormField<String>(
                    initialValue: _venueId,
                    decoration: const InputDecoration(labelText: 'Property'),
                    items: [
                      for (final venue in _venues)
                        if (_string(venue, 'id') case final String id)
                          DropdownMenuItem(
                            value: id,
                            child: Text(_string(venue, 'name') ?? 'Property'),
                          ),
                    ],
                    onChanged: (value) {
                      setState(() => _venueId = value);
                      _load();
                    },
                  ),
                ),
                if (_notice != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MobileSpacing.fieldInset,
                      MobileSpacing.xs,
                      MobileSpacing.fieldInset,
                      0,
                    ),
                    child: _MenuBanner(message: _notice!, error: false),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [_buildItems(), _buildCategories()],
                  ),
                ),
              ],
            ),
          ),
  );

  Widget _buildItems() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_items.isEmpty)
        const _MenuEmpty(
          title: 'No menu items',
          detail: 'Create a menu item for this property.',
        )
      else
        for (final item in _items) ...[
          Card(
            child: ListTile(
              leading: _uploadingPhotoIds.contains(_string(item, 'id'))
                  ? const SizedBox(
                      width: MobileLayout.compactThumbnailSize,
                      height: MobileLayout.compactThumbnailSize,
                      child: Center(
                        child: CircularProgressIndicator(
                          strokeWidth: MobileLayout.progressStrokeWidth,
                        ),
                      ),
                    )
                  : NetworkPhoto(
                      url: _string(item, 'photoUrl'),
                      size: MobileLayout.compactThumbnailSize,
                      placeholderIcon: Icons.restaurant_outlined,
                    ),
              title: Text(
                _string(item, 'name') ?? 'Menu item',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${item['price'] ?? 0} · '
                '${item['isAvailable'] == true ? 'Available' : "86'd"}',
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Menu item actions',
                onSelected: (action) {
                  if (action == 'photo') _uploadItemPhoto(item);
                  if (action == 'availability') _setAvailability(item);
                  if (action == 'delete') _deleteItem(item);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'photo',
                    enabled: !_uploadingPhotoIds.contains(_string(item, 'id')),
                    child: Text(
                      _string(item, 'photoUrl') == null
                          ? 'Upload photo'
                          : 'Change photo',
                    ),
                  ),
                  PopupMenuItem(
                    value: 'availability',
                    child: Text(
                      item['isAvailable'] == true
                          ? 'Mark unavailable'
                          : 'Mark available',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Deactivate'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildCategories() => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(MobileSpacing.fieldInset),
    children: [
      if (_categories.isEmpty)
        const _MenuEmpty(
          title: 'No menu categories',
          detail: 'Create a category for venue menu organization.',
        )
      else
        for (final category in _categories) ...[
          Card(
            child: ListTile(
              title: Text(
                _string(category, 'name') ?? 'Category',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text('Display order ${category['displayOrder'] ?? 0}'),
              trailing: PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == 'edit') _editCategory(category);
                  if (action == 'delete') _deleteCategory(category);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );
}

class _MenuBanner extends StatelessWidget {
  const _MenuBanner({required this.message, required this.error});
  final String message;
  final bool error;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: MobileSpacing.buttonVertical),
    padding: const EdgeInsets.all(MobileSpacing.sm),
    decoration: BoxDecoration(
      color: error ? MobilePalette.errorSurface : MobilePalette.successSurface,
      borderRadius: BorderRadius.circular(MobileRadius.control),
      border: Border.all(
        color: error
            ? MobilePalette.errorSurfaceBorder
            : MobilePalette.successSurfaceBorder,
      ),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: error ? MobilePalette.errorText : MobilePalette.successText,
      ),
    ),
  );
}

class _MenuEmpty extends StatelessWidget {
  const _MenuEmpty({required this.title, required this.detail});
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.restaurant_menu,
          size: MobileIconSize.emptyState,
          color: indigo,
        ),
        const SizedBox(height: MobileSpacing.xs),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: MobileSpacing.xxs),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(color: MobilePalette.mutedText),
        ),
      ],
    ),
  );
}

class _MenuError extends StatelessWidget {
  const _MenuError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline,
            color: MobilePalette.errorText,
            size: MobileIconSize.emptyState,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: MobileSpacing.sm),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

String? _string(Map<String, dynamic> record, String key) {
  final value = record[key];
  return value?.toString();
}
