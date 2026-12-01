package poscs.controller;

import java.util.List;
import java.util.Set;
import jakarta.servlet.RequestDispatcher;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.servlet.http.HttpSession;
import org.junit.Before;
import org.junit.Test;
import poscs.common.ListScope;
import poscs.dao.AddressDAO;
import poscs.dao.CustomerDAO;
import poscs.dao.EmployeeDAO;
import poscs.model.Enterprise;
import poscs.model.Province;
import poscs.model.Role;
import poscs.model.User;
import poscs.service.CustomerService;
import poscs.service.PermissionService;

import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

/**
 * Unit Test cho {@link CustomerListController} (UC-08, BR-12, BR-13, BR-14).
 */
public class CustomerListControllerTest {

    private static final String CONTEXT_PATH = "/POSCS";

    private CustomerListController controller;
    private CustomerDAO customerDAO;
    private EmployeeDAO employeeDAO;
    private AddressDAO addressDAO;
    private CustomerService customerService;
    private PermissionService permissionService;

    private HttpServletRequest request;
    private HttpServletResponse response;
    private HttpSession session;
    private RequestDispatcher dispatcher;

    @Before
    public void setUp() {
        customerDAO = mock(CustomerDAO.class);
        employeeDAO = mock(EmployeeDAO.class);
        addressDAO = mock(AddressDAO.class);
        customerService = mock(CustomerService.class);
        permissionService = mock(PermissionService.class);

        controller = new CustomerListController(customerDAO, employeeDAO, addressDAO, customerService, permissionService);

        request = mock(HttpServletRequest.class);
        response = mock(HttpServletResponse.class);
        session = mock(HttpSession.class);
        dispatcher = mock(RequestDispatcher.class);

        when(request.getSession(false)).thenReturn(session);
        when(request.getContextPath()).thenReturn(CONTEXT_PATH);
        when(request.getRequestDispatcher(CustomerControllerHelper.LIST_VIEW)).thenReturn(dispatcher);
    }

    private User loginAs(String roleName, Integer managerId) {
        User user = new User();
        user.setUserId(99);
        user.setFirstName("User");
        user.setLastName("99");
        user.setRole(new Role(1, roleName));
        user.setManagerId(managerId);
        when(session.getAttribute("currentUser")).thenReturn(user);
        when(employeeDAO.findById(99)).thenReturn(user);
        return user;
    }

    @Test
    public void list_withoutPermission_returns403Msg022() throws Exception {
        User user = loginAs("UnknownRole", null);
        when(permissionService.canViewCustomers(user)).thenReturn(false);

        controller.doGet(request, response);

        verify(response).sendError(HttpServletResponse.SC_FORBIDDEN, PermissionService.MSG_022);
        verify(customerService, never()).findAll(anyInt(), anyInt(), any(), any(), any(), any(), anyBoolean(), any(), any());
    }

    @Test
    public void list_defaultPageAndPageSize_BR12() throws Exception {
        User user = loginAs(PermissionService.ROLE_SALES, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.canManageCustomers(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        when(request.getParameter("page")).thenReturn(null); // Không truyền page -> mặc định 1
        when(customerService.findAll(eq(1), eq(10), any(), any(), any(), any(), eq(false), any(), any()))
                .thenReturn(List.of());
        when(customerService.countAll(any(), any(), any(), any(), any(), any())).thenReturn(0);

        controller.doGet(request, response);

        verify(request).setAttribute("currentPage", 1);
        verify(request).setAttribute("pageSize", 10);
        verify(request).setAttribute("canManage", true);
        verify(dispatcher).forward(request, response);
    }

    @Test
    public void list_pageNegativeOrZero_normalizesToOne_BR12() throws Exception {
        User user = loginAs(PermissionService.ROLE_ADMIN, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.canManageCustomers(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        when(request.getParameter("page")).thenReturn("-5");
        when(customerService.findAll(eq(1), eq(10), any(), any(), any(), any(), eq(false), any(), any()))
                .thenReturn(List.of());
        when(customerService.countAll(any(), any(), any(), any(), any(), any())).thenReturn(25);

        controller.doGet(request, response);

        verify(request).setAttribute("currentPage", 1);
        verify(request).setAttribute("totalPages", 3);
        verify(dispatcher).forward(request, response);
    }

    @Test
    public void list_preservesFiltersAndKeyword_BR13() throws Exception {
        User user = loginAs(PermissionService.ROLE_SALES, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.canManageCustomers(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        when(request.getParameter("keyword")).thenReturn("Viettel");
        when(request.getParameter("type")).thenReturn("Đại lý phân phối");
        when(request.getParameter("assigneeId")).thenReturn("15");
        when(request.getParameter("page")).thenReturn("2");
        when(request.getParameter("kind")).thenReturn("buyer");

        controller.doGet(request, response);

        verify(request).setAttribute("keyword", "Viettel");
        verify(request).setAttribute("typeFilter", "Đại lý phân phối");
        verify(request).setAttribute("assigneeFilter", 15);
        verify(request).setAttribute("currentPage", 2);
        verify(dispatcher).forward(request, response);
    }

    @Test
    public void list_supplierKind_clearsProvinceFilter() throws Exception {
        User user = loginAs(PermissionService.ROLE_ADMIN, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.canManageCustomers(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        when(request.getParameter("kind")).thenReturn("supplier");
        when(request.getParameterValues("provinceId")).thenReturn(new String[]{"1", "2"});

        controller.doGet(request, response);

        verify(request).setAttribute("provinceFilters", List.of());
        verify(request).setAttribute("showProvinceFilter", false);
        verify(request).setAttribute("kind", "supplier");
        verify(dispatcher).forward(request, response);
    }

    @Test
    public void list_emptyList_handledCleanly_BR14() throws Exception {
        User user = loginAs(PermissionService.ROLE_SALES, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.canManageCustomers(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        when(customerService.findAll(anyInt(), anyInt(), any(), any(), any(), any(), anyBoolean(), any(), any()))
                .thenReturn(List.of());
        when(customerService.countAll(any(), any(), any(), any(), any(), any())).thenReturn(0);

        controller.doGet(request, response);

        verify(request).setAttribute("customerList", List.of());
        verify(request).setAttribute("totalCount", 0);
        verify(request).setAttribute("totalPages", 1);
        verify(dispatcher).forward(request, response);
    }

    @Test
    public void list_salesWithTerritory_computesLockedIds() throws Exception {
        User user = loginAs(PermissionService.ROLE_SALES, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.canManageCustomers(user)).thenReturn(true);
        when(permissionService.isSales(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        Enterprise entInScope = new Enterprise();
        entInScope.setEnterpriseId(1);
        Enterprise entOutScope = new Enterprise();
        entOutScope.setEnterpriseId(2);

        when(customerService.findAll(anyInt(), anyInt(), any(), any(), any(), any(), eq(false), any(), any()))
                .thenReturn(List.of(entInScope, entOutScope));
        when(permissionService.isCustomerInScope(eq(user), eq(entInScope), any())).thenReturn(true);
        when(permissionService.isCustomerInScope(eq(user), eq(entOutScope), any())).thenReturn(false);

        controller.doGet(request, response);

        verify(request).setAttribute("lockedIds", Set.of(2));
        verify(dispatcher).forward(request, response);
    }

    @Test
    public void list_admin_noLockedIds() throws Exception {
        User user = loginAs(PermissionService.ROLE_ADMIN, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.canManageCustomers(user)).thenReturn(true);
        when(permissionService.isSales(user)).thenReturn(false);
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        Enterprise ent1 = new Enterprise();
        ent1.setEnterpriseId(1);
        when(customerService.findAll(anyInt(), anyInt(), any(), any(), any(), any(), eq(false), any(), any()))
                .thenReturn(List.of(ent1));

        controller.doGet(request, response);

        verify(request).setAttribute("lockedIds", Set.of());
        verify(dispatcher).forward(request, response);
    }

    // ------------------------------------------------------------------
    // Task 12.3: ô Phạm vi giữ lựa chọn "Của tôi" khi đang xem Toàn chi nhánh
    // ------------------------------------------------------------------

    @Test
    public void list_salesViewingAll_stillOffersMine() throws Exception {
        User user = loginAs(PermissionService.ROLE_SALES, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(user, "all")).thenReturn(ListScope.all());
        when(permissionService.getCustomerListScope(user, "mine")).thenReturn(ListScope.of(List.of(99), List.of()));
        when(request.getParameter("view")).thenReturn("all");

        controller.doGet(request, response);

        verify(request).setAttribute("viewFilter", "all");
        verify(request).setAttribute("viewNarrowed", false);
        verify(request).setAttribute("viewCanNarrow", true);
        verify(dispatcher).forward(request, response);
    }

    @Test
    public void list_salesViewingMine_offersMineWithoutSecondLookup() throws Exception {
        User user = loginAs(PermissionService.ROLE_SALES, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        when(permissionService.getCustomerListScope(user, "mine")).thenReturn(ListScope.of(List.of(99), List.of()));
        when(request.getParameter("view")).thenReturn("mine");

        controller.doGet(request, response);

        verify(request).setAttribute("viewNarrowed", true);
        verify(request).setAttribute("viewCanNarrow", true);
        verify(permissionService, times(1)).getCustomerListScope(eq(user), any());
    }

    @Test
    public void list_adminOrGeneral_noMineOption() throws Exception {
        User user = loginAs(PermissionService.ROLE_ADMIN, null);
        when(permissionService.canViewCustomers(user)).thenReturn(true);
        // Admin / Tổng hợp: "Của tôi" cũng ra toàn chi nhánh.
        when(permissionService.getCustomerListScope(eq(user), any())).thenReturn(ListScope.all());

        controller.doGet(request, response);

        verify(request).setAttribute("viewNarrowed", false);
        verify(request).setAttribute("viewCanNarrow", false);
    }

    /**
     * Đọc thẳng listcustomer.jsp (JUnit chạy ở thư mục gốc dự án): link Xuất Excel
     * và ba link phân trang mang tham số view như danh sách đang xem, và lựa chọn
     * "Của tôi" dựa vào viewCanNarrow chứ không phải viewNarrowed.
     */
    @Test
    public void listJsp_exportAndPagingCarryView_andMineOptionUsesCanNarrow() throws Exception {
        String jsp = new String(java.nio.file.Files.readAllBytes(
                java.nio.file.Paths.get("web", "jsp", "sale", "listcustomer.jsp")),
                java.nio.charset.StandardCharsets.UTF_8);
        java.util.regex.Matcher export = java.util.regex.Pattern
                .compile("href=\"[^\"]*action=exportExcel[^\"]*\"").matcher(jsp);
        org.junit.Assert.assertTrue("không thấy link Xuất Excel", export.find());
        org.junit.Assert.assertTrue(export.group(), export.group().contains("&view=${viewFilter}"));

        // QA Task 12.3: link phân trang (Trước / số trang / Sau) cũng phải mang view.
        java.util.regex.Matcher pageLink = java.util.regex.Pattern
                .compile("<a class=\"page-link\" href=\"([^\"]*)\"").matcher(jsp);
        int pageLinks = 0;
        while (pageLink.find()) {
            pageLinks++;
            org.junit.Assert.assertTrue(pageLink.group(1), pageLink.group(1).contains("&view=${viewFilter}"));
        }
        org.junit.Assert.assertEquals("số link phân trang", 3, pageLinks);

        int mineOption = jsp.indexOf("<option value=\"mine\"");
        org.junit.Assert.assertTrue("không thấy lựa chọn Của tôi", mineOption >= 0);
        int guard = jsp.lastIndexOf("<c:if test=", mineOption);
        org.junit.Assert.assertTrue(jsp.substring(guard, mineOption).contains("${viewCanNarrow}"));
    }
}
